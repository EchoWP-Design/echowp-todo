/// Barcode → Produktname: zuerst das Familien-Gedächtnis (Firestore), dann die freien
/// Datenbanken Open Food Facts / Open Products Facts / Open Beauty Facts (ohne Konto).
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'updater.dart' show appVersion;

/// EAN-8, UPC-A (12), EAN-13, GTIN-14: nur Ziffern.
bool isProductBarcode(String code) => RegExp(r'^(\d{8}|\d{12,14})$').hasMatch(code);

/// „3× Milch“; bei Anzahl 1 nur der Name.
String withQuantity(int qty, String name) => qty > 1 ? '$qty× ${name.trim()}' : name.trim();

/// Lesbarer Name aus einem Open-Food-Facts-Eintrag: Marke + Name + Menge („Weihenstephan H-Milch 1 l“).
String? productLabel(Map<String, dynamic> p) {
  String s(String k) => (p[k] as String? ?? '').trim();
  var name = [
    s('product_name_de'),
    s('product_name'),
    s('generic_name_de'),
    s('generic_name'),
  ].firstWhere((e) => e.isNotEmpty, orElse: () => '');
  if (name.isEmpty) return null;
  final brand = s('brands').split(',').first.trim();
  if (brand.isNotEmpty && !name.toLowerCase().contains(brand.toLowerCase())) name = '$brand $name';
  final qty = s('quantity');
  if (qty.isNotEmpty && qty.length <= 12 && !name.toLowerCase().contains(qty.toLowerCase())) name = '$name $qty';
  name = name.replaceAll(RegExp(r'\s+'), ' ');
  return name.length > 80 ? name.substring(0, 80).trim() : name;
}

class ProductLookup {
  static const hosts = ['world.openfoodfacts.org', 'world.openproductsfacts.org', 'world.openbeautyfacts.org'];
  static const _fields = 'product_name_de,product_name,generic_name_de,generic_name,brands,quantity';

  final http.Client _client;
  ProductLookup({http.Client? client}) : _client = client ?? http.Client();

  /// Name zum Barcode oder `null`, wenn keine Datenbank ihn kennt (oder kein Netz).
  Future<String?> name(String barcode) async {
    if (!isProductBarcode(barcode)) return null;
    for (final host in hosts) {
      try {
        final r = await _client
            .get(
              Uri.https(host, '/api/v2/product/$barcode.json', {'fields': _fields}),
              headers: {'User-Agent': 'EchoWP-ToDo/$appVersion (Android)'},
            )
            .timeout(const Duration(seconds: 6));
        if (r.statusCode != 200) continue;
        final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
        if (j['status'] != 1 || j['product'] is! Map) continue;
        final n = productLabel(Map<String, dynamic>.from(j['product'] as Map));
        if (n != null) return n;
      } catch (e) {
        debugPrint('Produktsuche $host: $e');
      }
    }
    return null;
  }
}
