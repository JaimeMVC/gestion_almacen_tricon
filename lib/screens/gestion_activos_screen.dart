import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/equipo.dart';
import '../models/perfil_usuario.dart';
import '../state/auth_state.dart';
import '../state/app_state.dart';
import '../services/activos_service.dart';
import '../services/excel_service.dart';

String _s(Map<String,dynamic>? r, String k) => r?[k]?.toString() ?? '';
String _fecha(Map<String,dynamic> r) => DateTime.tryParse(_s(r,'fecha'))?.toLocal().toString().split('.').first ?? '';
String _id(Map<String,dynamic> r) => _s(r,'id');

class GestionActivosScreen extends StatefulWidget {
  const GestionActivosScreen({super.key});
  @override State<GestionActivosScreen> createState() => _GestionActivosScreenState();
}
class _GestionActivosScreenState extends State<GestionActivosScreen> {
  List<Map<String,dynamic>> _personal=[], _categorias=[], _lugares=[], _estados=[];
  List<Equipo> _equipos=[];
  bool _cargando=true, _ocupado=false;
  String? _error;
  String _busqueda='', _tipo='', _estado='', _categoria='', _responsable='', _lugar='';
  bool get _admin => sessionState.puede(Permisos.gestionarMaestros);
  Map<String,dynamic>? _actual(Equipo e) {
    for(final r in _estados) { if(_s(r,'equipo_id')==e.id) return r; }
    return null;
  }
  String _status(Equipo e) => !e.activo ? 'INACTIVO' : _actual(e)?['estado']?.toString() ?? 'SIN LOCALIZAR';
  @override void initState(){super.initState(); _cargar();}
  Future<void> _cargar() async {
    if(!mounted) return;
    setState((){_cargando=true; _error=null;});
    try {
      final p=await ActivosService.listar('personal','nombre');
      final c=await ActivosService.listar('categorias_equipos','nombre');
      final l=await ActivosService.lugares();
      final e=await ActivosService.listar('vista_estado_equipos','id');
      await appState.cargarEquiposDesdeSupabase();
      if(appState.errorEquipos!=null) throw Exception(appState.errorEquipos);
      if(!mounted) return;
      setState((){_personal=p;_categorias=c;_lugares=l;_estados=e;_equipos=appState.equipos;});
    }catch(e){if(mounted)setState(()=>_error='$e');}
    finally{if(mounted)setState(()=>_cargando=false);}
  }
  void _mensaje(Object e){if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('$e')));}
  Future<void> _maestro(bool personal,[Map<String,dynamic>? fila]) async {
    final datos=await showDialog<Map<String,dynamic>>(context:context,builder:(_)=>_MaestroDialog(personal:personal,fila:fila));
    if(datos==null||!mounted)return;
    setState(()=>_ocupado=true);
    try{await ActivosService.guardar(personal?'personal':'categorias_equipos',datos,fila==null?null:_id(fila)); await _cargar(); _mensaje('Guardado correctamente');}
    catch(e){_mensaje(e);}finally{if(mounted)setState(()=>_ocupado=false);}
  }
  Future<void> _operar(Equipo e,String accion) async {
    final anterior=_actual(e);
    final datos=await showDialog<Map<String,dynamic>>(context:context,barrierDismissible:false,builder:(_)=>_OperacionDialog(equipo:e,accion:accion,personal:_personal,lugares:_lugares,anterior:anterior));
    if(datos==null||!mounted)return;
    setState(()=>_ocupado=true);
    try{
      final id=await ActivosService.db.rpc('registrar_movimiento_equipo',params:datos);
      await _cargar();
      _mensaje('Movimiento registrado. Comprobante disponible en Historial.');
      if(!mounted)return;
      final imprimir=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Movimiento registrado'),content:Text('Comprobante N.° $id'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('Cerrar')),if(sessionState.puede(Permisos.imprimirRemitos)) FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Imprimir PDF'))]));
      if(imprimir==true){final r=await ActivosService.db.from('movimientos_equipos').select().eq('id',id).single();await _pdf(r);}
    }catch(e){_mensaje(e);}finally{if(mounted)setState(()=>_ocupado=false);}
  }
  Future<void> _historial(Equipo e) async {
    setState(()=>_ocupado=true);
    try{
      final filas=await ActivosService.listar('movimientos_equipos','id',equipoId:e.id);
      if(!mounted)return;
      await showDialog<void>(context:context,builder:(c)=>AlertDialog(title:Text('Historial de asignaciones: ${e.etiqueta}'),content:SizedBox(width:650,height:440,child:filas.isEmpty?const Center(child:Text('Sin movimientos de equipo')):ListView.builder(itemCount:filas.length,itemBuilder:(_,i){final r=filas[i];return ListTile(title:Text('${_s(r,"accion")} · ${_fecha(r)}'),subtitle:Text('${_s(r,"responsable_anterior")} → ${_s(r,"responsable")}\n${_s(r,"lugar")} · ${_s(r,"condicion")}\n${_s(r,"observacion")}'),trailing:sessionState.puede(Permisos.imprimirRemitos)?IconButton(icon:const Icon(Icons.print),tooltip:'Comprobante PDF',onPressed:()async{try{await _pdf(r);}catch(e){_mensaje(e);}}):null); })),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cerrar'))]));
    }catch(e){_mensaje(e);}finally{if(mounted)setState(()=>_ocupado=false);}
  }
  Future<void> _pdf(Map<String,dynamic> r) async {
    if(!sessionState.puede(Permisos.imprimirRemitos))return;
    final doc=pw.Document();
    doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(36),build:(_)=>[
      pw.Text('TRICON WMS',style:pw.TextStyle(fontSize:23,fontWeight:pw.FontWeight.bold)),
      pw.Text('COMPROBANTE DE ${_s(r,"accion")}',style:pw.TextStyle(fontSize:16,fontWeight:pw.FontWeight.bold)),pw.Text('N.° EQ-${_id(r)} | ${_fecha(r)}'),pw.Divider(),
      for(final campo in {'equipo_codigo':'Código','equipo_descripcion':'Equipo','responsable_anterior':'Responsable anterior','responsable':'Responsable nuevo','lugar_anterior':'Ubicación anterior','lugar':'Ubicación destino','condicion':'Condición','fecha_prevista':'Devolución prevista','registrado_nombre':'Registrado por','observacion':'Observaciones'}.entries) pw.Padding(padding:const pw.EdgeInsets.symmetric(vertical:5),child:pw.Text('${campo.value}: ${_s(r,campo.key).isEmpty?"-":_s(r,campo.key)}')),
      pw.SizedBox(height:65),pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceAround,children:[for(final t in ['Firma de quien entrega','Firma de quien recibe']) pw.Column(children:[pw.Container(width:165,height:1,color:PdfColors.black),pw.SizedBox(height:7),pw.Text(t),pw.Text('Aclaración: __________________')])])
    ]));
    await Printing.layoutPdf(onLayout:(_)async=>doc.save(),name:'EQ-${_id(r)}.pdf');
  }
  Widget _filtro(String titulo,String valor,Map<String,String> opciones,ValueChanged<String> cambio)=>SizedBox(width:210,child:DropdownButtonFormField<String>(isExpanded:true,value:opciones.containsKey(valor)?valor:'',decoration:InputDecoration(labelText:titulo,border:const OutlineInputBorder()),items:opciones.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value,overflow:TextOverflow.ellipsis))).toList(),onChanged:(v)=>setState(()=>cambio(v??''))));
  List<Equipo> get _filtrados=>_equipos.where((e){final a=_actual(e);return (_tipo.isEmpty||e.tipo==_tipo)&&(_estado.isEmpty||_status(e)==_estado)&&(_categoria.isEmpty||e.categoriaId==_categoria)&&(_responsable.isEmpty||_s(a,'personal_id')==_responsable)&&(_lugar.isEmpty||'${_s(a,"lugar_tipo")}:${_s(a,"lugar_id")}'==_lugar)&&'${e.etiqueta} ${e.categoria} ${_s(a,"responsable")} ${_s(a,"lugar")}'.toLowerCase().contains(_busqueda.toLowerCase());}).toList();
  Widget _inventario(){final equipos=_filtrados;return LayoutBuilder(builder:(context, constraints)=>Column(children:[ConstrainedBox(constraints:BoxConstraints(maxHeight:constraints.maxHeight*.48),child:SingleChildScrollView(child:Padding(padding:const EdgeInsets.all(12),child:Wrap(spacing:10,runSpacing:10,children:[
    for(final k in ['ASIGNADO','DISPONIBLE','MANTENIMIENTO','SIN LOCALIZAR','INACTIVO']) Chip(label:Text('$k: ${_equipos.where((e)=>_status(e)==k).length}')),
    SizedBox(width:300,child:TextField(decoration:const InputDecoration(labelText:'Buscar equipo, persona o lugar',prefixIcon:Icon(Icons.search),border:OutlineInputBorder()),onChanged:(v)=>setState(()=>_busqueda=v))),
    _filtro('Tipo',_tipo,{'':'Todos','PESADO':'Pesados','MENOR':'Menores','SIN_CLASIFICAR':'Sin clasificar'},(v)=>_tipo=v),
    _filtro('Estado',_estado,{'':'Todos',for(final x in ['ASIGNADO','DISPONIBLE','MANTENIMIENTO','SIN LOCALIZAR','INACTIVO'])x:x},(v)=>_estado=v),
    _filtro('Categoría',_categoria,{'':'Todas',for(final r in _categorias)_id(r):_s(r,'nombre')},(v)=>_categoria=v),
    _filtro('Responsable',_responsable,{'':'Todos',for(final r in _personal)_id(r):_s(r,'nombre')},(v)=>_responsable=v),
    _filtro('Lugar',_lugar,{'':'Todos',for(final r in _lugares)'${_s(r,"tipo")}:${_id(r)}':_s(r,'etiqueta')},(v)=>_lugar=v),
    if(sessionState.puede(Permisos.exportarDatos)) OutlinedButton.icon(onPressed:()=>ExcelService.exportarInventarioEquipos(equipos.map((e){final a=_actual(e);return <String>[e.codigo,e.descripcion,e.tipo,e.categoria,_status(e),_s(a,'responsable'),_s(a,'lugar'),_s(a,'condicion'),_s(a,'fecha_prevista')];}).toList()),icon:const Icon(Icons.download),label:const Text('Excel')),
  ])))),Expanded(child:equipos.isEmpty?const Center(child:Text('No hay equipos para los filtros')):ListView.builder(itemCount:equipos.length,itemBuilder:(_,i){final e=equipos[i],a=_actual(e);return Card(child:ListTile(title:Text(e.etiqueta),subtitle:Text('${e.tipo} · ${e.categoria} · ${_status(e)}\nResponsable: ${_s(a,"responsable").isEmpty?"-":_s(a,"responsable")}\nUbicación: ${_s(a,"lugar").isEmpty?"Sin localizar":_s(a,"lugar")}'),isThreeLine:true,trailing:PopupMenuButton<String>(enabled:!_ocupado,onSelected:(v){if(v=='HISTORIAL'){_historial(e);}else{_operar(e,v);}},itemBuilder:(_)=>[
    const PopupMenuItem(value:'HISTORIAL',child:Text('Historial / PDF')),
    if(_admin&&e.activo) ...[if(_status(e)=='ASIGNADO') ...[const PopupMenuItem(value:'REASIGNACION',child:Text('Reasignar / cambiar ubicación')),const PopupMenuItem(value:'DEVOLUCION',child:Text('Devolver'))] else ...[if(_status(e)!='MANTENIMIENTO')const PopupMenuItem(value:'ASIGNACION',child:Text('Asignar')),const PopupMenuItem(value:'UBICACION',child:Text('Registrar ubicación / disponibilidad')),const PopupMenuItem(value:'MANTENIMIENTO',child:Text('Enviar a mantenimiento'))]],
  ])));}))]));}
  Widget _listaMaestro(bool personal){final filas=personal?_personal:_categorias;return Column(children:[if(_admin) Padding(padding:const EdgeInsets.all(12),child:FilledButton.icon(onPressed:_ocupado?null:()=>_maestro(personal),icon:const Icon(Icons.add),label:Text(personal?'Nuevo trabajador':'Nueva categoría'))),Expanded(child:ListView.builder(itemCount:filas.length,itemBuilder:(_,i){final f=filas[i];return ListTile(title:Text(personal?'${_s(f,"codigo")} - ${_s(f,"nombre")}':_s(f,'nombre')),subtitle:Text('${personal?_s(f,"cargo"):""} ${f["activo"]==true?"Activo":"Inactivo"}'),trailing:_admin?IconButton(onPressed:_ocupado?null:()=>_maestro(personal,f),icon:const Icon(Icons.edit)):null);}))]);}
  @override Widget build(BuildContext context)=>DefaultTabController(length:3,child:Scaffold(appBar:AppBar(title:const Text('Gestión de activos'),actions:[IconButton(onPressed:_ocupado||_cargando?null:_cargar,icon:const Icon(Icons.refresh))],bottom:const TabBar(tabs:[Tab(text:'Inventario'),Tab(text:'Personal'),Tab(text:'Categorías')])),body:_cargando?const Center(child:CircularProgressIndicator()):_error!=null?Center(child:Text('No se pudo cargar: $_error')):TabBarView(children:[_inventario(),_listaMaestro(true),_listaMaestro(false)])));
}

class _MaestroDialog extends StatefulWidget{
 const _MaestroDialog({required this.personal,this.fila});final bool personal;final Map<String,dynamic>? fila;
 @override State<_MaestroDialog> createState()=>_MaestroDialogState();
}
class _MaestroDialogState extends State<_MaestroDialog>{
 final key=GlobalKey<FormState>(); late final TextEditingController codigo,nombre,cargo,telefono;late bool activo;
 @override void initState(){super.initState();codigo=TextEditingController(text:_s(widget.fila,'codigo'));nombre=TextEditingController(text:_s(widget.fila,'nombre'));cargo=TextEditingController(text:_s(widget.fila,'cargo'));telefono=TextEditingController(text:_s(widget.fila,'telefono'));activo=widget.fila?['activo']!=false;}
 @override void dispose(){codigo.dispose();nombre.dispose();cargo.dispose();telefono.dispose();super.dispose();}
 Widget campo(TextEditingController c,String label,{bool requerido=false})=>Padding(padding:const EdgeInsets.only(bottom:12),child:TextFormField(controller:c,decoration:InputDecoration(labelText:label,border:const OutlineInputBorder()),validator:(v)=>requerido&&(v??'').trim().isEmpty?'Campo obligatorio':null));
 @override Widget build(BuildContext context)=>AlertDialog(title:Text(widget.personal?'Trabajador':'Categoría'),content:SizedBox(width:430,child:Form(key:key,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[if(widget.personal)campo(codigo,'Código *',requerido:true),campo(nombre,'Nombre *',requerido:true),if(widget.personal)...[campo(cargo,'Cargo'),campo(telefono,'Teléfono')],SwitchListTile(title:const Text('Activo'),value:activo,onChanged:(v)=>setState(()=>activo=v))])))),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:(){if(key.currentState!.validate())Navigator.pop(context,{'nombre':nombre.text.trim(),'activo':activo,if(widget.personal)...{'codigo':codigo.text.trim(),'cargo':cargo.text.trim(),'telefono':telefono.text.trim()}});},child:const Text('Guardar'))]);
}
class _OperacionDialog extends StatefulWidget{
 const _OperacionDialog({required this.equipo,required this.accion,required this.personal,required this.lugares,this.anterior});final Equipo equipo;final String accion;final List<Map<String,dynamic>> personal,lugares;final Map<String,dynamic>? anterior;
 @override State<_OperacionDialog> createState()=>_OperacionDialogState();
}
class _OperacionDialogState extends State<_OperacionDialog>{
 final key=GlobalKey<FormState>();final obs=TextEditingController();String? persona,lugar;String condicion='BUENO';DateTime? prevista;
 bool get requierePersona=>['ASIGNACION','REASIGNACION'].contains(widget.accion);
 List<Map<String,dynamic>> get lugares=>widget.lugares.where((r)=>widget.accion!='DEVOLUCION'||_s(r,'tipo')!='PROYECTO').toList();
 @override void dispose(){obs.dispose();super.dispose();}
 String fecha(DateTime d)=>d.toIso8601String().split('T').first;
 Widget selector(String titulo,String? valor,Map<String,String> items,ValueChanged<String?> cambio)=>Padding(padding:const EdgeInsets.only(bottom:12),child:DropdownButtonFormField<String>(isExpanded:true,value:valor,decoration:InputDecoration(labelText:titulo,border:const OutlineInputBorder()),items:items.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value,overflow:TextOverflow.ellipsis))).toList(),onChanged:cambio,validator:(v)=>v==null?'Seleccione una opción':null));
 @override Widget build(BuildContext context)=>AlertDialog(title:Text('${widget.accion} · ${widget.equipo.codigo}'),content:SizedBox(width:480,child:Form(key:key,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[Text(widget.equipo.descripcion),Text('Actual: ${_s(widget.anterior,"responsable")} · ${_s(widget.anterior,"lugar")}'),const SizedBox(height:14),if(requierePersona)selector('Trabajador *',persona,{for(final r in widget.personal.where((r)=>r['activo']==true))_id(r):'${_s(r,"codigo")} - ${_s(r,"nombre")}'},(v)=>setState(()=>persona=v)),selector('Ubicación / obra *',lugar,{for(final r in lugares)'${_s(r,"tipo")}:${_id(r)}':'${_s(r,"tipo")} · ${_s(r,"etiqueta")}'},(v)=>setState(()=>lugar=v)),selector('Condición *',condicion,{'BUENO':'Bueno','REGULAR':'Regular','MALO':'Malo'},(v)=>setState(()=>condicion=v!)),if(requierePersona)Wrap(children:[TextButton(onPressed:()async{final hoy=DateTime.now();final d=await showDatePicker(context:context,initialDate:prevista??hoy,firstDate:DateTime(hoy.year,hoy.month,hoy.day),lastDate:DateTime(hoy.year+10));if(d!=null&&mounted)setState(()=>prevista=d);},child:Text(prevista==null?'Fecha prevista (opcional)':fecha(prevista!))),if(prevista!=null)IconButton(onPressed:()=>setState(()=>prevista=null),icon:const Icon(Icons.close))]),TextFormField(controller:obs,maxLines:3,maxLength:500,decoration:const InputDecoration(labelText:'Observaciones',border:OutlineInputBorder()))])))),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:(){if(!key.currentState!.validate())return;final partes=lugar!.split(':');Navigator.pop(context,{'p_equipo_id':widget.equipo.id,'p_accion':widget.accion,'p_personal_id':requierePersona?persona:null,'p_lugar_tipo':partes.first,'p_lugar_id':partes.last,'p_condicion':condicion,'p_fecha_prevista':prevista==null?null:fecha(prevista!),'p_observacion':obs.text.trim(),'p_ultimo_id':widget.anterior?['id']});},child:const Text('Confirmar'))]);
}
