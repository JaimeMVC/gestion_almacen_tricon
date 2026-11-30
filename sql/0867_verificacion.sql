-- Solo lectura. Ejecutar en el SQL Editor después de la migración.
SELECT empresa_id, count(*) AS equipos, count(*) FILTER (WHERE categoria_id IS NULL) AS sin_categoria,
 count(*) FILTER (WHERE tipo_equipo='SIN_CLASIFICAR') AS por_clasificar FROM public.equipos GROUP BY empresa_id;
SELECT count(*) AS categorias_de_otra_empresa FROM public.equipos e JOIN public.categorias_equipos c ON c.id=e.categoria_id WHERE c.empresa_id<>e.empresa_id;
SELECT count(*) AS movimientos_inconsistentes FROM public.movimientos_equipos m JOIN public.equipos e ON e.id=m.equipo_id WHERE m.empresa_id<>e.empresa_id;
SELECT empresa_id,estado,count(*) FROM public.vista_estado_equipos GROUP BY empresa_id,estado;
SELECT 'almacenes' AS tabla,count(*) AS sin_empresa FROM public.almacenes WHERE empresa_id IS NULL
UNION ALL SELECT 'ubicaciones',count(*) FROM public.ubicaciones WHERE empresa_id IS NULL
UNION ALL SELECT 'proyectos',count(*) FROM public.proyectos WHERE empresa_id IS NULL;
