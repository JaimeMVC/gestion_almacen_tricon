import 'package:flutter/material.dart';

import '../models/equipo.dart';
import '../models/familia_material.dart';
import '../services/supabase_service.dart';
import '../models/material_item.dart';
import '../models/stock_item.dart';
import '../models/ubicacion.dart';
import '../services/excel_service.dart';
import '../services/activos_service.dart';
import '../state/app_state.dart';

class CargaMasivaScreen extends StatefulWidget {
  const CargaMasivaScreen({super.key});

  @override
  State<CargaMasivaScreen> createState() => _CargaMasivaScreenState();
}

class _CargaMasivaScreenState extends State<CargaMasivaScreen> {
  bool cargando = false;
  ImportPreview<Equipo>? previewEquipos;
  ImportPreview<MaterialItem>? previewMateriales;
  ImportPreview<Ubicacion>? previewUbicaciones;
  ImportPreview<StockItem>? previewStock;

  Future<void> _previsualizarEquipos() async {
    if (cargando) return;
    setState(() => previewEquipos = null);
    await _ejecutar(() async {
      final preview = await ExcelService.previsualizarEquipos();
      if (preview == null) return 'Operación cancelada';
      final categorias = await ActivosService.listar('categorias_equipos', 'nombre');
      final porNombre = {for(final c in categorias.where((c) => c['activo']==true)) c['nombre'].toString().trim().toLowerCase():c};
      await appState.cargarEquiposDesdeSupabase();
      if (appState.errorEquipos != null) throw Exception(appState.errorEquipos);
      final existentes = appState.equipos.map((e) => e.codigo.trim().toLowerCase()).toSet();
      final nuevos = <Equipo>[];
      final errores = List<String>.from(preview.errores);
      for(final e in preview.registrosValidos) {
        final c = porNombre[e.categoria.trim().toLowerCase()];
        if(existentes.contains(e.codigo.trim().toLowerCase())) {
          errores.add('${e.codigo}: equipo existente, omitido.');
        } else if(c==null) {
          errores.add('${e.codigo}: categoría inexistente o inactiva: ${e.categoria}.');
        } else {
          nuevos.add(Equipo(codigo:e.codigo, descripcion:e.descripcion, marca:e.marca, categoria:c['nombre'].toString(), categoriaId:c['id'].toString(), capacidad:e.capacidad,tipo:e.tipo));
        }
      }
      if (!mounted) return 'Archivo leído: ${preview.archivo}';
      setState(() => previewEquipos = ImportPreview(archivo:preview.archivo, registrosValidos:nuevos, errores:errores));
      return 'Archivo leído: ${preview.archivo}';
    });
  }

  Future<void> _previsualizarMateriales() async {
    if (cargando) return;
    setState(() => previewMateriales = null);
    await _ejecutar(() async {
      final preview = await ExcelService.previsualizarMateriales();
      if (preview == null) return 'Operación cancelada';
      final familias = await supabaseService.obtenerFamiliasMateriales();
      await appState.cargarMaterialesDesdeSupabase();
      final porNombre = {for (final f in familias.where((f) => f.activo)) FamiliaMaterial.normalizar(f.nombre): f};
      final codigos = appState.materiales.map((m) => m.codigo.trim().toLowerCase()).toSet();
      final validos = <MaterialItem>[];
      final errores = List<String>.from(preview.errores);
      for (final m in preview.registrosValidos) {
        final f = porNombre[FamiliaMaterial.normalizar(m.familia)];
        if (f == null) {
          errores.add('${m.codigo}: familia inexistente o inactiva: ${m.familia}.');
        } else if (codigos.contains(m.codigo.trim().toLowerCase())) {
          errores.add('${m.codigo}: el material ya existe; se omite para no sobrescribirlo.');
        } else {
          validos.add(MaterialItem(codigo: m.codigo, nombre: m.nombre, familia: f.nombre, familiaId: f.id, observacion: m.observacion));
        }
      }
      if (!mounted) return 'Archivo leído: ${preview.archivo}';
      setState(() => previewMateriales = ImportPreview(archivo: preview.archivo, registrosValidos: validos, errores: errores));
      return 'Archivo leído: ${preview.archivo}';
    });
  }

  Future<void> _previsualizarUbicaciones() async {
    await _ejecutar(() async {
      final preview = await ExcelService.previsualizarUbicaciones();
      if (preview == null) return 'Operación cancelada';
      setState(() => previewUbicaciones = preview);
      return 'Archivo leído: ${preview.archivo}';
    });
  }

  Future<void> _previsualizarStock() async {
    if (cargando) return;
    setState(() => previewStock = null);
    await _ejecutar(() async {
      final preview = await ExcelService.previsualizarStock();
      if (preview == null) return 'Operación cancelada';
      await appState.cargarMaterialesDesdeSupabase();
      final porCodigo = {for (final m in appState.materiales) m.codigo.trim().toLowerCase(): m};
      final validos = <StockItem>[];
      final errores = List<String>.from(preview.errores);
      for (final item in preview.registrosValidos) {
        final material = porCodigo[item.material.codigo.trim().toLowerCase()];
        if (material == null || FamiliaMaterial.normalizar(material.familia) != FamiliaMaterial.normalizar(item.material.familia)) {
          errores.add('${item.material.codigo}: material inexistente o familia distinta del maestro.');
        } else {
          validos.add(StockItem(material: material, ubicacion: item.ubicacion, cantidad: item.cantidad));
        }
      }
      if (!mounted) return 'Archivo leído: ${preview.archivo}';
      setState(() => previewStock = ImportPreview(archivo: preview.archivo, registrosValidos: validos, errores: errores));
      return 'Archivo leído: ${preview.archivo}';
    });
  }

  Future<void> _ejecutar(Future<String> Function() accion) async {
    setState(() => cargando = true);
    try {
      final mensaje = await accion();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mensaje)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error durante la operación: $e')));
    } finally {
      if (mounted) setState(() => cargando = false);
    }
  }

  Future<void> _confirmarEquipos() async {
    final preview = previewEquipos;
    if (preview == null) return;
    await _ejecutar(() async {
      final importados = await appState.cargaMasivaEquipos(preview.registrosValidos);
      if (!mounted) return 'Equipos importados: $importados';
      setState(() => previewEquipos = null);
      return 'Equipos importados correctamente: $importados';
    });
  }

  Future<void> _confirmarMateriales() async {
    final preview = previewMateriales;
    if (preview == null) return;
    if (cargando) return;
    await _ejecutar(() async {
      await supabaseService.importarMateriales(preview.registrosValidos);
      if (mounted) setState(() => previewMateriales = null);
      try {
        await appState.cargarMaterialesDesdeSupabase();
      } catch (e) {
        return 'Materiales guardados: ${preview.cantidadValida}. No se pudo refrescar el maestro: $e';
      }
      return 'Materiales importados en Supabase: ${preview.cantidadValida}';
    });
  }

  Future<void> _confirmarUbicaciones() async {
    final preview = previewUbicaciones;
    if (preview == null) return;
    appState.cargaMasivaUbicaciones(preview.registrosValidos);
    setState(() => previewUbicaciones = null);
    _mensaje('Ubicaciones importadas: ${preview.cantidadValida}');
  }

  Future<void> _confirmarStock() async {
    final preview = previewStock;
    if (preview == null) return;
    appState.cargaMasivaStock(preview.registrosValidos);
    setState(() => previewStock = null);
    _mensaje('Registros de stock importados: ${preview.cantidadValida}');
  }

  void _mensaje(String texto) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: ListView(
        children: [
          const Text('Carga masiva', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text('Importá datos desde archivos Excel .xlsx. Primero se previsualizan y validan los datos; luego confirmás la importación.'),
          const SizedBox(height: 22),
          if (cargando) const LinearProgressIndicator(),
          const SizedBox(height: 12),
          _ImportCard<Equipo>(
            title: 'Equipos / Activos',
            description: 'Admite tu maestro de flota. Columnas: Codigo, Descripcion del activo, MARCA, Categoria, Capacidad. La columna N° se ignora.',
            icon: Icons.precision_manufacturing,
            preview: previewEquipos,
            onDownload: ExcelService.descargarPlantillaEquipos,
            onPreview: _previsualizarEquipos,
            onConfirm: _confirmarEquipos,
            onCancel: () => setState(() => previewEquipos = null),
          ),
          _ImportCard<MaterialItem>(
            title: 'Materiales',
            description: 'Columnas: codigo, descripcion, familia, observacion. Solo altas nuevas con familias activas existentes. Los códigos existentes se omiten.',
            icon: Icons.inventory_2,
            preview: previewMateriales,
            onDownload: ExcelService.descargarPlantillaMateriales,
            onPreview: _previsualizarMateriales,
            onConfirm: _confirmarMateriales,
            onCancel: () => setState(() => previewMateriales = null),
          ),
          _ImportCard<Ubicacion>(
            title: 'Ubicaciones',
            description: 'Columnas esperadas: codigo, descripcion.',
            icon: Icons.location_on,
            preview: previewUbicaciones,
            onDownload: ExcelService.descargarPlantillaUbicaciones,
            onPreview: _previsualizarUbicaciones,
            onConfirm: _confirmarUbicaciones,
            onCancel: () => setState(() => previewUbicaciones = null),
          ),
          _ImportCard<StockItem>(
            title: 'Stock inicial / recepción masiva',
            description: 'Función local preexistente: no persiste el stock en Supabase. Solo admite materiales del maestro. Columnas: codigo, descripcion, familia, ubicacion, cantidad, observacion.',
            icon: Icons.warehouse,
            preview: previewStock,
            onDownload: ExcelService.descargarPlantillaStock,
            onPreview: _previsualizarStock,
            onConfirm: _confirmarStock,
            onCancel: () => setState(() => previewStock = null),
          ),
        ],
      ),
    );
  }
}

class _ImportCard<T> extends StatelessWidget {
  final String title;
  final String description;
  final IconData icon;
  final ImportPreview<T>? preview;
  final VoidCallback onDownload;
  final VoidCallback onPreview;
  final Future<void> Function() onConfirm;
  final VoidCallback onCancel;

  const _ImportCard({
    required this.title,
    required this.description,
    required this.icon,
    required this.preview,
    required this.onDownload,
    required this.onPreview,
    required this.onConfirm,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final p = preview;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(child: Icon(icon)),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      Text(description),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(onPressed: onDownload, icon: const Icon(Icons.download), label: const Text('Plantilla')),
                const SizedBox(width: 8),
                FilledButton.icon(onPressed: onPreview, icon: const Icon(Icons.upload_file), label: const Text('Seleccionar archivo')),
              ],
            ),
            if (p != null) ...[
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFBFDBFE)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Archivo: ${p.archivo}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text('Registros válidos: ${p.cantidadValida}'),
                    Text('Errores detectados: ${p.errores.length}'),
                    if (p.errores.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      const Text('Errores:', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      ...p.errores.take(8).map((e) => Text('• $e')),
                      if (p.errores.length > 8) Text('• ... y ${p.errores.length - 8} errores más'),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(onPressed: onCancel, child: const Text('Cancelar')),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: p.cantidadValida > 0 ? onConfirm : null,
                          icon: const Icon(Icons.check),
                          label: const Text('Confirmar importación'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
