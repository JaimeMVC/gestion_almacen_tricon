-- Solo lectura. Ejecutar después de la migración.
SELECT empresa_id, count(*) AS materiales,
       count(familia_id) AS vinculados,
       count(*) FILTER (WHERE familia_id IS NULL) AS sin_familia
FROM public.materiales GROUP BY empresa_id ORDER BY empresa_id;

SELECT f.empresa_id, f.codigo, f.nombre, f.activo,
       count(m.id) AS materiales_asociados,
       count(m.id) FILTER (WHERE m.activo) AS materiales_activos
FROM public.familias_materiales f
LEFT JOIN public.materiales m ON m.familia_id = f.id AND m.empresa_id = f.empresa_id
GROUP BY f.id ORDER BY f.empresa_id, f.nombre;

-- Debe devolver 0 filas.
SELECT m.id, m.codigo, m.familia, m.familia_id
FROM public.materiales m LEFT JOIN public.familias_materiales f
  ON f.id = m.familia_id AND f.empresa_id = m.empresa_id
WHERE f.id IS NULL OR m.familia IS DISTINCT FROM f.nombre;
