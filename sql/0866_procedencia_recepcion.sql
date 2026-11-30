-- TRICON WMS v0.8.6.6. Ejecutar primero en pruebas. Migración aditiva.
BEGIN;
-- No reutilizar movimientos.equipo_id: representa el destino de consumo.
CREATE TABLE public.recepcion_procedencias (
  movimiento_id uuid PRIMARY KEY REFERENCES public.movimientos(id) ON DELETE RESTRICT,
  empresa_id uuid NOT NULL REFERENCES public.empresas(id),
  equipo_id uuid REFERENCES public.equipos(id) ON DELETE SET NULL,
  equipo_codigo text NOT NULL DEFAULT '',
  equipo_descripcion text NOT NULL DEFAULT '',
  entregado_por text NOT NULL DEFAULT '' CHECK (char_length(entregado_por) <= 200),
  creado_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.recepcion_procedencias ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.recepcion_procedencias FROM PUBLIC, anon, authenticated;
-- Función interna: registra la procedencia del ingreso exacto y conserva el nombre histórico.
CREATE FUNCTION public.tricon_guardar_procedencia(p_movimiento_id uuid, p_equipo_id uuid, p_entregado_por text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  e uuid := public.empresa_actual_id();
  eq public.equipos%ROWTYPE;
  nombre text := btrim(coalesce(p_entregado_por,''));
BEGIN
  IF e IS NULL OR auth.uid() IS NULL OR NOT coalesce(public.usuario_tiene_permiso('recepcionar'), false) THEN
    RAISE EXCEPTION 'Sin permiso para registrar procedencia';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.movimientos WHERE id=p_movimiento_id AND empresa_id=e AND tipo='INGRESO') THEN
    RAISE EXCEPTION 'Movimiento de ingreso inválido o de otra empresa';
  END IF;
  IF p_equipo_id IS NULL AND nombre='' THEN RETURN; END IF;
  IF char_length(nombre)>200 THEN RAISE EXCEPTION 'Entregado por: máximo 200 caracteres'; END IF;
  -- En un reintento de tránsito no cambiar el registro histórico ni exigir que el equipo siga activo.
  IF EXISTS (SELECT 1 FROM public.recepcion_procedencias WHERE movimiento_id=p_movimiento_id AND empresa_id=e) THEN RETURN; END IF;
  IF p_equipo_id IS NOT NULL THEN
    SELECT * INTO eq FROM public.equipos WHERE id=p_equipo_id AND empresa_id=e AND activo FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Equipo de procedencia inválido, inactivo o de otra empresa'; END IF;
  END IF;
  INSERT INTO public.recepcion_procedencias(movimiento_id,empresa_id,equipo_id,equipo_codigo,equipo_descripcion,entregado_por)
  VALUES(p_movimiento_id,e,p_equipo_id,coalesce(eq.codigo,''),coalesce(eq.descripcion,''),nombre)
  ON CONFLICT(movimiento_id) DO NOTHING;
END; $$;
REVOKE ALL ON FUNCTION public.tricon_guardar_procedencia(uuid,uuid,text) FROM PUBLIC, anon, authenticated;

-- La recepción existente y su nueva procedencia se ejecutan en la misma transacción.
CREATE FUNCTION public.registrar_recepcion_con_procedencia(
  p_material_id uuid,p_almacen_id uuid,p_ubicacion_id uuid,p_cantidad numeric,p_costo_unitario numeric,
  p_moneda text,p_proveedor_id uuid,p_region_id uuid,p_orden_compra text,p_factura text,
  p_fecha_compra date,p_usuario text,p_observacion text,p_equipo_procedencia_id uuid,p_entregado_por text
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE e uuid := public.empresa_actual_id(); mov uuid;
BEGIN
  IF e IS NULL OR auth.uid() IS NULL OR NOT coalesce(public.usuario_tiene_permiso('recepcionar'),false) THEN
    RAISE EXCEPTION 'Sin permiso para recepcionar';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.materiales WHERE id=p_material_id AND empresa_id=e AND activo)
    OR NOT EXISTS (SELECT 1 FROM public.almacenes WHERE id=p_almacen_id AND empresa_id=e AND activo)
    OR NOT EXISTS (SELECT 1 FROM public.ubicaciones WHERE id=p_ubicacion_id AND almacen_id=p_almacen_id AND empresa_id=e AND activa AND codigo<>'TRANSITO')
    OR (p_proveedor_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.proveedores WHERE id=p_proveedor_id AND empresa_id=e AND activo))
    OR (p_region_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.regiones WHERE id=p_region_id AND empresa_id=e AND activa)) THEN
    RAISE EXCEPTION 'Maestros inválidos o de otra empresa';
  END IF;
  IF p_cantidad IS NULL OR p_cantidad<=0 OR p_cantidad::text IN ('NaN','Infinity','-Infinity') OR p_costo_unitario IS NULL OR p_costo_unitario<0 OR p_costo_unitario::text IN ('NaN','Infinity','-Infinity') OR p_moneda IS NULL THEN RAISE EXCEPTION 'Cantidad, costo o moneda inválidos'; END IF;
  mov := public.registrar_recepcion(p_material_id,p_almacen_id,p_ubicacion_id,p_cantidad,p_costo_unitario,p_moneda,p_proveedor_id,p_region_id,p_orden_compra,p_factura,p_fecha_compra,p_usuario,p_observacion);
  PERFORM public.tricon_guardar_procedencia(mov,p_equipo_procedencia_id,p_entregado_por);
  RETURN mov;
END; $$;
REVOKE ALL ON FUNCTION public.registrar_recepcion_con_procedencia(uuid,uuid,uuid,numeric,numeric,text,uuid,uuid,text,text,date,text,text,uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.registrar_recepcion_con_procedencia(uuid,uuid,uuid,numeric,numeric,text,uuid,uuid,text,text,date,text,text,uuid,text) TO authenticated;

-- Conserva el identificador de solicitud y JSON completos de la operación original.
CREATE FUNCTION public.registrar_transito_con_procedencia(p_id uuid,p_datos jsonb)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE e uuid := public.empresa_actual_id(); rem uuid; mov uuid;
BEGIN
  IF e IS NULL OR auth.uid() IS NULL OR NOT coalesce(public.usuario_tiene_permiso('recepcionar'),false) OR NOT coalesce(public.usuario_tiene_permiso('despachar'),false) THEN
    RAISE EXCEPTION 'Sin permiso para tránsito directo';
  END IF;
  rem := public.registrar_transito_directo(p_id,p_datos);
  SELECT id INTO STRICT mov FROM public.movimientos WHERE remito_id=rem AND empresa_id=e AND tipo='INGRESO';
  PERFORM public.tricon_guardar_procedencia(mov,(p_datos->>'equipo_procedencia_id')::uuid,p_datos->>'entregado_por');
  RETURN rem;
END; $$;
REVOKE ALL ON FUNCTION public.registrar_transito_con_procedencia(uuid,jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.registrar_transito_con_procedencia(uuid,jsonb) TO authenticated;

-- No reemplaza la vista existente. La nueva consulta limita explícitamente a la empresa autenticada.
CREATE VIEW public.vista_movimientos_con_procedencia WITH (security_barrier=true) AS
SELECT v.*, p.equipo_id AS equipo_procedencia_id,
  coalesce(p.equipo_codigo,'') AS equipo_procedencia_codigo,
  coalesce(p.equipo_descripcion,'') AS equipo_procedencia_descripcion,
  coalesce(p.entregado_por,'') AS entregado_por
FROM public.vista_movimientos_detallados v
JOIN public.movimientos m ON m.id=v.id
LEFT JOIN public.recepcion_procedencias p ON p.movimiento_id=m.id AND p.empresa_id=m.empresa_id
WHERE auth.uid() IS NOT NULL AND m.empresa_id=public.empresa_actual_id();
REVOKE ALL ON public.vista_movimientos_con_procedencia FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.vista_movimientos_con_procedencia TO authenticated;
NOTIFY pgrst, 'reload schema';
COMMIT;
