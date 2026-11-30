-- TRICON WMS 0.8.6.7. Una sola ejecución, primero en pruebas.
BEGIN;
LOCK TABLE public.equipos IN SHARE ROW EXCLUSIVE MODE;
CREATE TABLE public.categorias_equipos (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), empresa_id uuid NOT NULL DEFAULT public.empresa_actual_id() REFERENCES public.empresas(id),
 nombre text NOT NULL CHECK (btrim(nombre)<>''), activo boolean NOT NULL DEFAULT true,
 UNIQUE(id,empresa_id)
);
CREATE UNIQUE INDEX categorias_equipos_nombre_uk ON public.categorias_equipos(empresa_id,lower(btrim(nombre)));
INSERT INTO public.categorias_equipos(empresa_id,nombre)
SELECT DISTINCT ON (empresa_id,lower(btrim(coalesce(nullif(btrim(categoria),''),'SIN CLASIFICAR')))) empresa_id,coalesce(nullif(btrim(categoria),''),'SIN CLASIFICAR')
FROM public.equipos ORDER BY empresa_id,lower(btrim(coalesce(nullif(btrim(categoria),''),'SIN CLASIFICAR'))),categoria;
ALTER TABLE public.equipos ADD COLUMN tipo_equipo text NOT NULL DEFAULT 'SIN_CLASIFICAR' CHECK(tipo_equipo IN ('PESADO','MENOR','SIN_CLASIFICAR')),
 ADD COLUMN categoria_id uuid, ADD COLUMN modelo text NOT NULL DEFAULT '', ADD COLUMN numero_serie text NOT NULL DEFAULT '', ADD COLUMN observaciones text NOT NULL DEFAULT '';
UPDATE public.equipos e SET categoria_id=c.id,categoria=c.nombre FROM public.categorias_equipos c
WHERE e.empresa_id=c.empresa_id AND lower(btrim(coalesce(nullif(btrim(e.categoria),''),'SIN CLASIFICAR')))=lower(btrim(c.nombre));
ALTER TABLE public.equipos ALTER COLUMN categoria_id SET NOT NULL;
ALTER TABLE public.equipos ADD CONSTRAINT equipos_categoria_empresa_fk FOREIGN KEY(categoria_id,empresa_id) REFERENCES public.categorias_equipos(id,empresa_id);
CREATE TABLE public.personal (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), empresa_id uuid NOT NULL DEFAULT public.empresa_actual_id() REFERENCES public.empresas(id),
 codigo text NOT NULL CHECK(btrim(codigo)<>''), nombre text NOT NULL CHECK(btrim(nombre)<>''), cargo text NOT NULL DEFAULT '', telefono text NOT NULL DEFAULT '', activo boolean NOT NULL DEFAULT true,
 UNIQUE(id,empresa_id)
);
CREATE UNIQUE INDEX personal_codigo_uk ON public.personal(empresa_id,lower(btrim(codigo)));
-- Registro inmutable. Cada evento contiene el nuevo estado y las etiquetas históricas.
CREATE TABLE public.movimientos_equipos (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, empresa_id uuid NOT NULL REFERENCES public.empresas(id), equipo_id uuid NOT NULL REFERENCES public.equipos(id) ON DELETE RESTRICT,
 fecha timestamptz NOT NULL DEFAULT clock_timestamp(), accion text NOT NULL CHECK(accion IN ('ASIGNACION','REASIGNACION','DEVOLUCION','UBICACION','MANTENIMIENTO')),
 estado text NOT NULL CHECK(estado IN ('ASIGNADO','DISPONIBLE','MANTENIMIENTO')),
 personal_id uuid, responsable text NOT NULL DEFAULT '', responsable_anterior text NOT NULL DEFAULT '',
 lugar_tipo text NOT NULL CHECK(lugar_tipo IN ('ALMACEN','UBICACION','PROYECTO')), lugar_id uuid NOT NULL, lugar text NOT NULL, lugar_anterior text NOT NULL DEFAULT '',
 equipo_codigo text NOT NULL, equipo_descripcion text NOT NULL, condicion text NOT NULL CHECK(condicion IN ('BUENO','REGULAR','MALO')),
 fecha_prevista date, observacion text NOT NULL DEFAULT '', registrado_por uuid NOT NULL, registrado_nombre text NOT NULL,
 FOREIGN KEY(personal_id,empresa_id) REFERENCES public.personal(id,empresa_id),
 CHECK((estado='ASIGNADO')=(personal_id IS NOT NULL)),
 CHECK(char_length(observacion)<=500)
);
CREATE INDEX movimientos_equipos_ultimo_idx ON public.movimientos_equipos(empresa_id,equipo_id,id DESC);
CREATE VIEW public.vista_estado_equipos WITH (security_invoker=true) AS
 SELECT DISTINCT ON (empresa_id,equipo_id) * FROM public.movimientos_equipos ORDER BY empresa_id,equipo_id,id DESC;
ALTER TABLE public.categorias_equipos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.personal ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.movimientos_equipos ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.categorias_equipos,public.personal,public.movimientos_equipos,public.vista_estado_equipos FROM PUBLIC,anon,authenticated;
GRANT SELECT ON public.categorias_equipos,public.personal,public.movimientos_equipos,public.vista_estado_equipos TO authenticated;
GRANT INSERT(nombre,activo),UPDATE(nombre,activo) ON public.categorias_equipos TO authenticated;
GRANT INSERT(codigo,nombre,cargo,telefono,activo),UPDATE(codigo,nombre,cargo,telefono,activo) ON public.personal TO authenticated;
CREATE POLICY categoria_equipo_select ON public.categorias_equipos FOR SELECT TO authenticated USING(empresa_id=public.empresa_actual_id());
CREATE POLICY categoria_equipo_insert ON public.categorias_equipos FOR INSERT TO authenticated WITH CHECK(empresa_id=public.empresa_actual_id() AND public.usuario_tiene_permiso('gestionar_maestros'));
CREATE POLICY categoria_equipo_update ON public.categorias_equipos FOR UPDATE TO authenticated USING(empresa_id=public.empresa_actual_id() AND public.usuario_tiene_permiso('gestionar_maestros')) WITH CHECK(empresa_id=public.empresa_actual_id() AND public.usuario_tiene_permiso('gestionar_maestros'));
CREATE POLICY personal_select ON public.personal FOR SELECT TO authenticated USING(empresa_id=public.empresa_actual_id() AND public.usuario_tiene_permiso('ver_maestros'));
CREATE POLICY personal_insert ON public.personal FOR INSERT TO authenticated WITH CHECK(empresa_id=public.empresa_actual_id() AND public.usuario_tiene_permiso('gestionar_maestros'));
CREATE POLICY personal_update ON public.personal FOR UPDATE TO authenticated USING(empresa_id=public.empresa_actual_id() AND public.usuario_tiene_permiso('gestionar_maestros')) WITH CHECK(empresa_id=public.empresa_actual_id() AND public.usuario_tiene_permiso('gestionar_maestros'));
CREATE POLICY movimientos_equipos_select ON public.movimientos_equipos FOR SELECT TO authenticated USING(empresa_id=public.empresa_actual_id() AND public.usuario_tiene_permiso('ver_maestros'));
-- Compatibilidad con categoría textual y clientes antiguos. No se crean categorías libremente.
CREATE FUNCTION public.tricon_categoria_equipo() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE c public.categorias_equipos%ROWTYPE;
BEGIN
 IF TG_OP='UPDATE' THEN
  IF NEW.empresa_id IS DISTINCT FROM OLD.empresa_id THEN RAISE EXCEPTION 'No se puede cambiar la empresa'; END IF;
  IF OLD.activo AND NOT NEW.activo AND EXISTS(SELECT 1 FROM public.vista_estado_equipos WHERE equipo_id=OLD.id AND estado='ASIGNADO') THEN RAISE EXCEPTION 'Devuelva el equipo antes de inactivarlo'; END IF;
 END IF;
 IF NEW.categoria_id IS NULL THEN
  SELECT * INTO c FROM public.categorias_equipos WHERE empresa_id=NEW.empresa_id AND lower(btrim(nombre))=lower(btrim(NEW.categoria));
 ELSE
  SELECT * INTO c FROM public.categorias_equipos WHERE id=NEW.categoria_id AND empresa_id=NEW.empresa_id;
 END IF;
 IF c.id IS NULL THEN RAISE EXCEPTION 'Seleccione una categoría registrada'; END IF;
 IF NOT c.activo THEN
  IF TG_OP='INSERT' THEN RAISE EXCEPTION 'Categoría inactiva'; END IF;
  IF c.id IS DISTINCT FROM OLD.categoria_id THEN RAISE EXCEPTION 'Categoría inactiva'; END IF;
 END IF;
 NEW.categoria_id:=c.id; NEW.categoria:=c.nombre; RETURN NEW;
END $$;
CREATE TRIGGER equipo_categoria_validar BEFORE INSERT OR UPDATE ON public.equipos FOR EACH ROW EXECUTE FUNCTION public.tricon_categoria_equipo();
CREATE FUNCTION public.tricon_categoria_equipo_nombre() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$ BEGIN
 UPDATE public.equipos SET categoria=NEW.nombre WHERE categoria_id=NEW.id AND empresa_id=NEW.empresa_id; RETURN NEW;
END $$;
CREATE TRIGGER equipo_categoria_nombre AFTER UPDATE OF nombre ON public.categorias_equipos FOR EACH ROW WHEN(OLD.nombre IS DISTINCT FROM NEW.nombre) EXECUTE FUNCTION public.tricon_categoria_equipo_nombre();
CREATE FUNCTION public.tricon_personal_inactivar() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$ BEGIN
 IF OLD.activo AND NOT NEW.activo AND EXISTS(SELECT 1 FROM public.vista_estado_equipos WHERE personal_id=OLD.id AND estado='ASIGNADO') THEN RAISE EXCEPTION 'El trabajador tiene equipos asignados'; END IF; RETURN NEW;
END $$;
CREATE TRIGGER personal_inactivar BEFORE UPDATE OF activo ON public.personal FOR EACH ROW EXECUTE FUNCTION public.tricon_personal_inactivar();
REVOKE ALL ON FUNCTION public.tricon_categoria_equipo(),public.tricon_categoria_equipo_nombre(),public.tricon_personal_inactivar() FROM PUBLIC,anon,authenticated;
-- Catálogo de ubicaciones aislado aun si las políticas antiguas de almacenes son públicas.
CREATE FUNCTION public.lugares_gestion_equipos() RETURNS TABLE(tipo text,id uuid,etiqueta text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT 'ALMACEN'::text,a.id,a.codigo||' - '||a.nombre FROM public.almacenes a WHERE a.empresa_id=public.empresa_actual_id() AND a.activo AND public.usuario_tiene_permiso('ver_maestros')
 UNION ALL SELECT 'UBICACION',u.id,a.codigo||' / '||u.codigo FROM public.ubicaciones u JOIN public.almacenes a ON a.id=u.almacen_id WHERE u.empresa_id=public.empresa_actual_id() AND a.empresa_id=u.empresa_id AND u.activa AND a.activo AND public.usuario_tiene_permiso('ver_maestros')
 UNION ALL SELECT 'PROYECTO',p.id,p.codigo||' - '||p.nombre FROM public.proyectos p WHERE p.empresa_id=public.empresa_actual_id() AND p.activo AND public.usuario_tiene_permiso('ver_maestros');
$$;
CREATE FUNCTION public.registrar_movimiento_equipo(p_equipo_id uuid,p_accion text,p_personal_id uuid,p_lugar_tipo text,p_lugar_id uuid,p_condicion text,p_fecha_prevista date,p_observacion text,p_ultimo_id bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE emp uuid:=public.empresa_actual_id(); eq public.equipos%ROWTYPE; ant public.movimientos_equipos%ROWTYPE; per public.personal%ROWTYPE; dest text; est text; nuevo bigint; usr text;
BEGIN
 IF auth.uid() IS NULL OR emp IS NULL OR NOT coalesce(public.usuario_tiene_permiso('gestionar_maestros'),false) THEN RAISE EXCEPTION 'Sin permiso para gestionar equipos'; END IF;
 SELECT * INTO eq FROM public.equipos WHERE id=p_equipo_id AND empresa_id=emp AND activo FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Equipo inválido o inactivo'; END IF;
 SELECT * INTO ant FROM public.movimientos_equipos WHERE equipo_id=eq.id AND empresa_id=emp ORDER BY id DESC LIMIT 1;
 IF ant.id IS DISTINCT FROM p_ultimo_id THEN RAISE EXCEPTION 'El equipo cambió. Actualice antes de continuar'; END IF;
 SELECT l.etiqueta INTO dest FROM public.lugares_gestion_equipos() l WHERE l.tipo=p_lugar_tipo AND l.id=p_lugar_id;
 IF dest IS NULL THEN RAISE EXCEPTION 'Lugar inválido o inactivo'; END IF;
 IF p_accion IN ('ASIGNACION','REASIGNACION') THEN
  IF p_accion='ASIGNACION' AND ant.estado IN ('ASIGNADO','MANTENIMIENTO') THEN RAISE EXCEPTION 'Equipo no disponible para asignación'; END IF;
  IF p_accion='REASIGNACION' AND ant.estado IS DISTINCT FROM 'ASIGNADO' THEN RAISE EXCEPTION 'No existe asignación vigente'; END IF;
  SELECT * INTO per FROM public.personal WHERE id=p_personal_id AND empresa_id=emp AND activo FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Trabajador inválido o inactivo'; END IF;
  IF p_fecha_prevista IS NOT NULL AND p_fecha_prevista<CURRENT_DATE THEN RAISE EXCEPTION 'Fecha prevista anterior a hoy'; END IF;
  est:='ASIGNADO';
 ELSE
  IF p_personal_id IS NOT NULL OR p_fecha_prevista IS NOT NULL THEN RAISE EXCEPTION 'Esta operación no admite responsable ni fecha prevista'; END IF;
  IF p_accion='DEVOLUCION' THEN
   IF ant.estado IS DISTINCT FROM 'ASIGNADO' OR p_lugar_tipo NOT IN ('ALMACEN','UBICACION') THEN RAISE EXCEPTION 'La devolución requiere una asignación y un almacén'; END IF; est:='DISPONIBLE';
  ELSIF p_accion='UBICACION' THEN
   IF ant.estado='ASIGNADO' THEN RAISE EXCEPTION 'Use reasignación o devolución'; END IF; est:='DISPONIBLE';
  ELSIF p_accion='MANTENIMIENTO' THEN
   IF ant.estado='ASIGNADO' THEN RAISE EXCEPTION 'Devuelva el equipo primero'; END IF; est:='MANTENIMIENTO';
  ELSE RAISE EXCEPTION 'Acción inválida'; END IF;
 END IF;
 SELECT nombre INTO usr FROM public.perfiles_usuario WHERE id=auth.uid() AND empresa_id=emp AND activo;
 INSERT INTO public.movimientos_equipos(empresa_id,equipo_id,accion,estado,personal_id,responsable,responsable_anterior,lugar_tipo,lugar_id,lugar,lugar_anterior,equipo_codigo,equipo_descripcion,condicion,fecha_prevista,observacion,registrado_por,registrado_nombre)
 VALUES(emp,eq.id,p_accion,est,per.id,coalesce(per.codigo||' - '||per.nombre,''),coalesce(ant.responsable,''),p_lugar_tipo,p_lugar_id,dest,coalesce(ant.lugar,''),eq.codigo,eq.descripcion,p_condicion,p_fecha_prevista,coalesce(p_observacion,''),auth.uid(),coalesce(usr,'')) RETURNING id INTO nuevo;
 RETURN nuevo;
END $$;
REVOKE ALL ON FUNCTION public.lugares_gestion_equipos(),public.registrar_movimiento_equipo(uuid,text,uuid,text,uuid,text,date,text,bigint) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.lugares_gestion_equipos(),public.registrar_movimiento_equipo(uuid,text,uuid,text,uuid,text,date,text,bigint) TO authenticated;
COMMIT;
