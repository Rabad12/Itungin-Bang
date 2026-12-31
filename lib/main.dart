import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

import 'app.dart';
import 'device/key_store.dart';
import 'logic/db.dart';
import 'logic/gemini.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await openAppDb(databaseFactory, '${await getDatabasesPath()}/itungin.db');
  final client = http.Client();
  runApp(
    App(
      services: Services(
        store: Store(db),
        loadKey: getKey,
        saveKey: setKey,
        read: ({required key, required text, photoBase64, required ctx}) =>
            readWithGemini(client: client, key: key, text: text, photoBase64: photoBase64, ctx: ctx),
      ),
    ),
  );
}
