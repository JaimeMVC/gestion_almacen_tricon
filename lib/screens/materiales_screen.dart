import 'package:flutter/material.dart';
import '../models/material_item.dart';
import '../models/familia_material.dart';
import '../models/perfil_usuario.dart';
import '../services/supabase_service.dart';
import '../state/app_state.dart';
import '../state/auth_state.dart';

class MaterialesScreen extends StatefulWidget {
  const MaterialesScreen({super.key});
  @override
  State<MaterialesScreen> createState() => _MaterialesScreenState();
}

class _MaterialesScreenState extends State<MaterialesScreen> {
  String busqueda = '';
  String? filtroFamilia;
  List<FamiliaMaterial> familias = [];
  bool cargando = true;
  String? error;
  bool get puedeEditar => sessionState.puede(Permisos.gestionarMaestros);

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() { cargando = true; error = null; });
    try {
      final nuevas = await supabaseService.obtenerFamiliasMateriales();
      await appState.cargarMaterialesDesdeSupabase();
      if (!mounted) return;
      setState(() {
        familias = nuevas;
        if (!familias.any((f) => f.id == filtroFamilia)) filtroFamilia = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => cargando = false);
    }
  }

  List<MaterialItem> get materialesFiltrados {
    final texto = busqueda.toLowerCase();
    return appState.materiales.where((m) =>
      (filtroFamilia == null || m.familiaId == filtroFamilia) &&
      (m.codigo.toLowerCase().contains(texto) ||
       m.nombre.toLowerCase().contains(texto) ||
       m.familia.toLowerCase().contains(texto))).toList();
  }

  Future<void> _abrirFormulario({MaterialItem? material}) async {
    if (!puedeEditar || cargando) return;
    final guardado = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _MaterialDialog(material: material, familias: familias));
    if (guardado == true && mounted) await _cargar();
  }

  Future<void> _abrirFamilias() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const _FamiliasPage()));
    if (mounted) await _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final materiales = materialesFiltrados;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Maestro de Materiales', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(onPressed: cargando ? null : _abrirFamilias, icon: const Icon(Icons.category), label: const Text('Familias')),
          if (puedeEditar) FilledButton.icon(onPressed: cargando || error != null ? null : () => _abrirFormulario(), icon: const Icon(Icons.add), label: const Text('Nuevo material')),
          IconButton(tooltip: 'Actualizar', onPressed: cargando ? null : _cargar, icon: const Icon(Icons.refresh)),
        ]),
        const SizedBox(height: 12),
        if (cargando) const LinearProgressIndicator(),
        if (error != null) Text('No se pudieron cargar los maestros: $error'),
        TextField(decoration: const InputDecoration(labelText: 'Buscar por código, descripción o familia', prefixIcon: Icon(Icons.search), border: OutlineInputBorder()), onChanged: (v) => setState(() => busqueda = v)),
        const SizedBox(height: 12),
        DropdownButton<String>(isExpanded: true, value: filtroFamilia ?? '',
          items: [const DropdownMenuItem(value: '', child: Text('Todas las familias')),
            ...familias.map((f) => DropdownMenuItem(value: f.id, child: Text('${f.nombre}${f.activo ? '' : ' (inactiva)'}', overflow: TextOverflow.ellipsis)))],
          onChanged: (v) => setState(() => filtroFamilia = v == '' ? null : v)),
        Text('${materiales.length} materiales'),
        const SizedBox(height: 8),
        Expanded(child: materiales.isEmpty
          ? const Center(child: Text('No se encontraron materiales.'))
          : ListView.separated(itemCount: materiales.length, separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, index) { final m = materiales[index]; return Card(child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.inventory_2)),
                title: Text('${m.codigo} - ${m.nombre}', style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('Familia: ${m.familia}'),
                trailing: puedeEditar ? IconButton(icon: const Icon(Icons.edit), onPressed: cargando || error != null ? null : () => _abrirFormulario(material: m)) : null,
              )); })),
      ]),
    );
  }
}

class _MaterialDialog extends StatefulWidget {
  final MaterialItem? material;
  final List<FamiliaMaterial> familias;
  const _MaterialDialog({this.material, required this.familias});
  @override
  State<_MaterialDialog> createState() => _MaterialDialogState();
}

class _MaterialDialogState extends State<_MaterialDialog> {
  late final TextEditingController codigo, nombre, observacion;
  String? familiaId;
  String filtro = '';
  bool guardando = false;
  String? error;
  @override
  void initState() {
    super.initState();
    codigo = TextEditingController(text: widget.material?.codigo);
    nombre = TextEditingController(text: widget.material?.nombre);
    observacion = TextEditingController(text: widget.material?.observacion);
    final id = widget.material?.familiaId;
    familiaId = widget.familias.any((f) => f.id == id) ? id : null;
  }
  @override
  void dispose() { codigo.dispose(); nombre.dispose(); observacion.dispose(); super.dispose(); }

  Future<void> _guardar() async {
    if (guardando) return;
    final seleccion = widget.familias.where((f) => f.id == familiaId).toList();
    if (codigo.text.trim().isEmpty || nombre.text.trim().isEmpty || seleccion.isEmpty) {
      setState(() => error = 'Código, descripción y familia son obligatorios.'); return;
    }
    final f = seleccion.single;
    if (!f.activo && f.id != widget.material?.familiaId) {
      setState(() => error = 'Seleccione una familia activa.'); return;
    }
    setState(() { guardando = true; error = null; });
    try {
      await supabaseService.guardarMaterial(MaterialItem(id: widget.material?.id ?? '',
        codigo: codigo.text.trim(), nombre: nombre.text.trim(), familia: f.nombre,
        familiaId: f.id, observacion: observacion.text.trim()));
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() { error = e.toString(); guardando = false; });
    }
  }

  Widget _campo(TextEditingController c, String label, IconData icon) => TextField(
    controller: c, enabled: !guardando, decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), prefixIcon: Icon(icon)));

  @override
  Widget build(BuildContext context) {
    final opciones = widget.familias.where((f) =>
      (f.activo || f.id == widget.material?.familiaId) &&
      (f.id == familiaId || '${f.codigo} ${f.nombre}'.toLowerCase().contains(filtro))).toList();
    return PopScope(canPop: !guardando, child: AlertDialog(
      title: Text(widget.material == null ? 'Nuevo material' : 'Editar material'),
      content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        _campo(codigo, 'Código de pieza', Icons.qr_code), const SizedBox(height: 12),
        _campo(nombre, 'Descripción', Icons.description), const SizedBox(height: 12),
        TextField(enabled: !guardando, decoration: const InputDecoration(labelText: 'Buscar familia', prefixIcon: Icon(Icons.search), border: OutlineInputBorder()), onChanged: (v) => setState(() => filtro = v.trim().toLowerCase())),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(value: familiaId, isExpanded: true,
          decoration: const InputDecoration(labelText: 'Familia *', border: OutlineInputBorder(), prefixIcon: Icon(Icons.category)),
          items: opciones.map((f) => DropdownMenuItem(value: f.id, child: Text('${f.nombre}${f.activo ? '' : ' (inactiva)'}', overflow: TextOverflow.ellipsis))).toList(),
          onChanged: guardando ? null : (v) => setState(() => familiaId = v)),
        if (opciones.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('No hay familias disponibles. Cree una en Familias o cambie la búsqueda.')),
        const SizedBox(height: 12), _campo(observacion, 'Observaciones', Icons.notes),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        if (guardando) const LinearProgressIndicator(),
      ]))), actions: [
        TextButton(onPressed: guardando ? null : () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton.icon(onPressed: guardando ? null : _guardar, icon: const Icon(Icons.save), label: const Text('Guardar')),
      ]));
  }
}

class _FamiliasPage extends StatefulWidget {
  const _FamiliasPage();
  @override
  State<_FamiliasPage> createState() => _FamiliasPageState();
}

class _FamiliasPageState extends State<_FamiliasPage> {
  List<FamiliaMaterial> familias = [];
  String busqueda = '';
  bool cargando = true;
  String? error;
  bool get puedeEditar => sessionState.puede(Permisos.gestionarMaestros);
  @override
  void initState() { super.initState(); _cargar(); }
  Future<void> _cargar() async {
    setState(() { cargando = true; error = null; });
    try {
      final datos = await supabaseService.obtenerFamiliasMateriales();
      await appState.cargarMaterialesDesdeSupabase();
      if (mounted) setState(() => familias = datos);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally { if (mounted) setState(() => cargando = false); }
  }
  Future<void> _editar([FamiliaMaterial? f]) async {
    final resultado = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => _FamiliaDialog(familia: f));
    if (resultado == true && mounted) await _cargar();
  }
  @override
  Widget build(BuildContext context) {
    final lista = familias.where((f) => '${f.codigo} ${f.nombre} ${f.descripcion}'.toLowerCase().contains(busqueda)).toList();
    final cantidades = <String, int>{};
    for (final m in appState.materiales) { cantidades.update(m.familiaId, (v) => v + 1, ifAbsent: () => 1); }
    return Scaffold(appBar: AppBar(title: const Text('Familias de materiales')), body: Padding(
      padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (puedeEditar) FilledButton.icon(onPressed: cargando || error != null ? null : () => _editar(), icon: const Icon(Icons.add), label: const Text('Nueva familia')),
          IconButton(onPressed: cargando ? null : _cargar, icon: const Icon(Icons.refresh), tooltip: 'Actualizar'),
        ]),
        const SizedBox(height: 12),
        TextField(decoration: const InputDecoration(labelText: 'Buscar familia', prefixIcon: Icon(Icons.search), border: OutlineInputBorder()), onChanged: (v) => setState(() => busqueda = v.trim().toLowerCase())),
        if (cargando) const LinearProgressIndicator(),
        if (error != null) Text('Error: $error'),
        const SizedBox(height: 8),
        Text('${lista.length} familias'),
        Expanded(child: ListView.builder(itemCount: lista.length, itemBuilder: (_, i) {
          final f = lista[i];
          return Card(child: ListTile(title: Text('${f.codigo} - ${f.nombre}'),
            subtitle: Text('${f.activo ? 'Activa' : 'Inactiva'} · ${cantidades[f.id] ?? 0} materiales activos${f.descripcion.isEmpty ? '' : '\n${f.descripcion}'}'),
            trailing: puedeEditar ? IconButton(tooltip: 'Editar / cambiar estado', icon: const Icon(Icons.edit), onPressed: cargando || error != null ? null : () => _editar(f)) : null));
        })),
      ])));
  }
}

class _FamiliaDialog extends StatefulWidget {
  final FamiliaMaterial? familia;
  const _FamiliaDialog({this.familia});
  @override
  State<_FamiliaDialog> createState() => _FamiliaDialogState();
}
class _FamiliaDialogState extends State<_FamiliaDialog> {
  late final TextEditingController nombre, descripcion;
  late bool activo;
  bool guardando = false;
  String? error;
  @override
  void initState() { super.initState(); nombre = TextEditingController(text: widget.familia?.nombre); descripcion = TextEditingController(text: widget.familia?.descripcion); activo = widget.familia?.activo ?? true; }
  @override
  void dispose() { nombre.dispose(); descripcion.dispose(); super.dispose(); }
  Future<void> _guardar() async {
    if (guardando) return;
    final n = nombre.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (n.isEmpty) { setState(() => error = 'El nombre es obligatorio.'); return; }
    setState(() { guardando = true; error = null; });
    try {
      await supabaseService.guardarFamiliaMaterial(FamiliaMaterial(id: widget.familia?.id ?? '', nombre: n, descripcion: descripcion.text.trim(), activo: activo));
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) { if (mounted) setState(() { guardando = false; error = e.toString(); }); }
  }
  @override
  Widget build(BuildContext context) => PopScope(canPop: !guardando, child: AlertDialog(
    title: Text(widget.familia == null ? 'Nueva familia' : 'Editar familia'),
    content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      if (widget.familia != null) Text('Código: ${widget.familia!.codigo}'),
      TextField(controller: nombre, enabled: !guardando, decoration: const InputDecoration(labelText: 'Nombre *', border: OutlineInputBorder())), const SizedBox(height: 12),
      TextField(controller: descripcion, enabled: !guardando, decoration: const InputDecoration(labelText: 'Descripción (opcional)', border: OutlineInputBorder())),
      SwitchListTile(title: const Text('Activa'), subtitle: const Text('Al desactivar, se conservan los materiales vinculados.'), value: activo, onChanged: guardando ? null : (v) => setState(() => activo = v)),
      if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      if (guardando) const LinearProgressIndicator(),
    ]))), actions: [TextButton(onPressed: guardando ? null : () => Navigator.of(context).pop(), child: const Text('Cancelar')),
      FilledButton(onPressed: guardando ? null : _guardar, child: const Text('Guardar'))]));
}
