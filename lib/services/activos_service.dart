import 'package:supabase_flutter/supabase_flutter.dart';

class ActivosService {
  static SupabaseClient get db => Supabase.instance.client;
  static Future<List<Map<String, dynamic>>> listar(String tabla, String orden,
      {String? equipoId}) async {
    final resultado = <Map<String, dynamic>>[];
    for (var inicio = 0; ; inicio += 500) {
      var q = db.from(tabla).select();
      if (equipoId != null) q = q.eq('equipo_id', equipoId);
      final ordenado = q.order(orden, ascending: orden != 'id');
      final rows = await (orden == 'id' ? ordenado : ordenado.order('id')).range(inicio, inicio + 499);
      resultado.addAll(rows.map((r) => Map<String, dynamic>.from(r)));
      if (rows.length < 500) return resultado;
    }
  }
  static Future<List<Map<String, dynamic>>> lugares() async {
    final rows = await db.rpc('lugares_gestion_equipos');
    return (rows as List).map((r) => Map<String,dynamic>.from(r as Map)).toList();
  }
  static Future<void> guardar(String tabla, Map<String,dynamic> datos, String? id) async {
    if (id == null) {
      await db.from(tabla).insert(datos).select('id').single();
    } else {
      await db.from(tabla).update(datos).eq('id',id).select('id').single();
    }
  }
}
