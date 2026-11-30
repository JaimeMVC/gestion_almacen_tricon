class Equipo {
  final String id;
  final String codigo;
  final String descripcion;
  final String marca;
  final String categoria;
  final String capacidad;
  final bool activo;
  final String tipo, categoriaId, modelo, numeroSerie, observaciones;

  const Equipo({
    this.id = '',
    required this.codigo,
    required this.descripcion,
    this.marca = '',
    this.categoria = '',
    this.capacidad = '',
    this.activo = true,
    this.tipo = 'SIN_CLASIFICAR', this.categoriaId = '', this.modelo = '',
    this.numeroSerie = '', this.observaciones = '', 
  });

  factory Equipo.fromMap(Map<String, dynamic> map) => Equipo(
        id: map['id']?.toString() ?? '',
        codigo: map['codigo']?.toString() ?? '',
        descripcion: map['descripcion']?.toString() ?? '',
        marca: map['marca']?.toString() ?? '',
        categoria: map['categoria']?.toString() ?? '',
        capacidad: map['capacidad']?.toString() ?? '',
        activo: map['activo'] as bool? ?? true,
        tipo: map['tipo_equipo']?.toString() ?? 'SIN_CLASIFICAR',
        categoriaId: map['categoria_id']?.toString() ?? '',
        modelo: map['modelo']?.toString() ?? '',
        numeroSerie: map['numero_serie']?.toString() ?? '',
        observaciones: map['observaciones']?.toString() ?? '',
      );

  Map<String, dynamic> toMap() => {
        'codigo': codigo.trim(),
        'descripcion': descripcion.trim(),
        'marca': marca.trim(),
        'categoria': categoria.trim(),
        'capacidad': capacidad.trim(),
        'activo': activo,
        'tipo_equipo': tipo,
        'categoria_id': categoriaId.isEmpty ? null : categoriaId,
        'modelo': modelo.trim(), 'numero_serie': numeroSerie.trim(),
        'observaciones': observaciones.trim(),
      };

  String get etiqueta => '$codigo - $descripcion';
}
