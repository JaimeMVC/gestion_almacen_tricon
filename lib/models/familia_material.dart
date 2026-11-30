class FamiliaMaterial {
  final String id;
  final String codigo;
  final String nombre;
  final String descripcion;
  final bool activo;

  const FamiliaMaterial({this.id = '', this.codigo = '', required this.nombre,
    this.descripcion = '', this.activo = true});

  factory FamiliaMaterial.fromMap(Map<String, dynamic> row) => FamiliaMaterial(
    id: row['id'].toString(),
    codigo: 'F${row['codigo'].toString().padLeft(5, '0')}',
    nombre: row['nombre']?.toString() ?? '',
    descripcion: row['descripcion']?.toString() ?? '',
    activo: row['activo'] == true,
  );

  static String normalizar(String nombre) =>
      nombre.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
}
