-- TRICON WMS v0.8.6.5 | aplicar primero en pruebas, desde SQL Editor.
-- Migración transaccional de una sola ejecución. No cambia stock ni movimientos.
BEGIN;
LOCK TABLE public.materiales IN SHARE ROW EXCLUSIVE MODE;
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_policies WHERE schemaname = 'public' AND tablename = 'materiales' AND policyname <> 'materiales_publico') THEN
    RAISE EXCEPTION 'Hay políticas de materiales distintas a las revisadas. Revisar antes de migrar.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.materiales WHERE empresa_id IS NULL) THEN
    RAISE EXCEPTION 'Hay materiales sin empresa_id. Resolver su pertenencia antes de migrar; no se han aplicado cambios.';
  END IF;
END $$;

CREATE FUNCTION public.normalizar_familia_material(p_nombre text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT lower(btrim(regexp_replace(coalesce(p_nombre, ''), '[[:space:]]+', ' ', 'g')));
$$;

CREATE TABLE public.familias_materiales (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  empresa_id uuid NOT NULL DEFAULT public.empresa_actual_id() REFERENCES public.empresas(id),
  codigo bigint GENERATED ALWAYS AS IDENTITY UNIQUE,
  nombre text NOT NULL CHECK (public.normalizar_familia_material(nombre) <> ''),
  descripcion text NOT NULL DEFAULT '',
  activo boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id, empresa_id)
);
CREATE UNIQUE INDEX familias_materiales_nombre_empresa_uk
  ON public.familias_materiales (empresa_id, public.normalizar_familia_material(nombre));

-- Mantener todas las denominaciones salvo diferencias de mayúsculas/espacios.
-- Ante variantes equivalentes, elegir la más frecuente, sin fusionar errores ortográficos.
WITH nombres AS (
  SELECT empresa_id,
         CASE WHEN public.normalizar_familia_material(familia) = '' THEN 'SIN CLASIFICAR'
              ELSE btrim(regexp_replace(familia, '[[:space:]]+', ' ', 'g')) END AS nombre,
         count(*) AS total
  FROM public.materiales GROUP BY 1, 2
), elegidos AS (
  SELECT DISTINCT ON (empresa_id, public.normalizar_familia_material(nombre)) empresa_id, nombre
  FROM nombres ORDER BY empresa_id, public.normalizar_familia_material(nombre), total DESC, nombre
)
INSERT INTO public.familias_materiales (empresa_id, nombre)
SELECT empresa_id, nombre FROM elegidos ORDER BY empresa_id, nombre;

ALTER TABLE public.materiales ADD COLUMN familia_id uuid;
UPDATE public.materiales m SET familia_id = f.id, familia = f.nombre
FROM public.familias_materiales f
WHERE m.empresa_id = f.empresa_id
  AND public.normalizar_familia_material(f.nombre) = CASE
    WHEN public.normalizar_familia_material(m.familia) = '' THEN 'sin clasificar'
    ELSE public.normalizar_familia_material(m.familia) END;
ALTER TABLE public.materiales ALTER COLUMN empresa_id SET NOT NULL;
ALTER TABLE public.materiales ALTER COLUMN familia_id SET NOT NULL;
ALTER TABLE public.materiales ADD CONSTRAINT materiales_familia_empresa_fk
  FOREIGN KEY (familia_id, empresa_id) REFERENCES public.familias_materiales(id, empresa_id) ON DELETE RESTRICT;
CREATE INDEX materiales_familia_id_idx ON public.materiales(familia_id);

-- Mantener texto de familia para las vistas, reportes y clientes previos.
-- Un cliente anterior puede elegir una familia existente por nombre; no puede inventarla.
CREATE FUNCTION public.tricon_validar_familia_material() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE f public.familias_materiales%ROWTYPE;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF NEW.empresa_id IS DISTINCT FROM OLD.empresa_id THEN
      RAISE EXCEPTION 'No se permite cambiar la empresa de un material';
    END IF;
    SELECT * INTO f FROM public.familias_materiales
    WHERE id = NEW.familia_id AND empresa_id = NEW.empresa_id FOR SHARE;
    IF f.id IS NOT NULL AND public.normalizar_familia_material(NEW.familia) <> public.normalizar_familia_material(f.nombre) THEN
      RAISE EXCEPTION 'La familia fue modificada o no coincide con el maestro. Actualice la pantalla';
    END IF;
  ELSIF NEW.familia_id IS NULL THEN
    SELECT * INTO f FROM public.familias_materiales
    WHERE empresa_id = NEW.empresa_id
      AND public.normalizar_familia_material(nombre) = public.normalizar_familia_material(NEW.familia)
    FOR SHARE;
  ELSE
    SELECT * INTO f FROM public.familias_materiales
    WHERE id = NEW.familia_id AND empresa_id = NEW.empresa_id FOR SHARE;
  END IF;
  IF f.id IS NULL THEN RAISE EXCEPTION 'Seleccione una familia existente de su empresa'; END IF;
  IF NOT f.activo THEN
    IF TG_OP = 'INSERT' THEN RAISE EXCEPTION 'La familia está inactiva'; END IF;
    IF f.id IS DISTINCT FROM OLD.familia_id THEN RAISE EXCEPTION 'La familia está inactiva'; END IF;
  END IF;
  NEW.familia_id := f.id;
  NEW.familia := f.nombre;
  RETURN NEW;
END $$;
CREATE TRIGGER materiales_validar_familia BEFORE INSERT OR UPDATE OF familia_id, familia, empresa_id
ON public.materiales FOR EACH ROW EXECUTE FUNCTION public.tricon_validar_familia_material();

CREATE FUNCTION public.tricon_propagar_nombre_familia() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  UPDATE public.materiales SET familia = NEW.nombre
  WHERE familia_id = NEW.id AND empresa_id = NEW.empresa_id;
  RETURN NEW;
END $$;
CREATE TRIGGER familias_propagar_nombre AFTER UPDATE OF nombre ON public.familias_materiales
FOR EACH ROW WHEN (OLD.nombre IS DISTINCT FROM NEW.nombre)
EXECUTE FUNCTION public.tricon_propagar_nombre_familia();
REVOKE ALL ON FUNCTION public.tricon_validar_familia_material() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.tricon_propagar_nombre_familia() FROM PUBLIC, anon, authenticated;

-- El maestro es consultable por usuarios activos de la empresa; edición solo con permiso.
ALTER TABLE public.familias_materiales ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.familias_materiales FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT (nombre, descripcion, activo), UPDATE (nombre, descripcion, activo)
ON public.familias_materiales TO authenticated;
GRANT EXECUTE ON FUNCTION public.normalizar_familia_material(text) TO authenticated;
CREATE POLICY familias_select_empresa ON public.familias_materiales FOR SELECT TO authenticated
USING (empresa_id = public.empresa_actual_id());
CREATE POLICY familias_insert_admin ON public.familias_materiales FOR INSERT TO authenticated
WITH CHECK (empresa_id = public.empresa_actual_id() AND public.usuario_tiene_permiso('gestionar_maestros'));
CREATE POLICY familias_update_admin ON public.familias_materiales FOR UPDATE TO authenticated
USING (empresa_id = public.empresa_actual_id() AND public.usuario_tiene_permiso('gestionar_maestros'))
WITH CHECK (empresa_id = public.empresa_actual_id() AND public.usuario_tiene_permiso('gestionar_maestros'));

-- Sustituye exclusivamente la política pública de materiales encontrada en el CSV.
ALTER TABLE public.materiales ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS materiales_publico ON public.materiales;
REVOKE ALL ON public.materiales FROM anon;
REVOKE DELETE, TRUNCATE ON public.materiales FROM authenticated;
CREATE POLICY materiales_select_empresa_0865 ON public.materiales FOR SELECT TO authenticated
USING (empresa_id = public.empresa_actual_id());
CREATE POLICY materiales_insert_admin_0865 ON public.materiales FOR INSERT TO authenticated
WITH CHECK (empresa_id = public.empresa_actual_id() AND public.usuario_tiene_permiso('gestionar_maestros'));
CREATE POLICY materiales_update_admin_0865 ON public.materiales FOR UPDATE TO authenticated
USING (empresa_id = public.empresa_actual_id() AND public.usuario_tiene_permiso('gestionar_maestros'))
WITH CHECK (empresa_id = public.empresa_actual_id() AND public.usuario_tiene_permiso('gestionar_maestros'));
COMMIT;
