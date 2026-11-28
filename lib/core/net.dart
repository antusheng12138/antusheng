/// 网络层：统一的 Dio 客户端（UA、超时、自签证书容忍、编码兜底）。
library;

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

const String kAndroidUA =
    'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Mobile Safari/537.36';

class Net {
  Net._();

  static final Dio dio = _build();

  static Dio _build() {
    final options = BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 20),
      sendTimeout: const Duration(seconds: 8),
      responseType: ResponseType.bytes,
      followRedirects: true,
      maxRedirects: 5,
      validateStatus: (code) => code != null && code < 500,
      headers: {'User-Agent': kAndroidUA, 'Accept': '*/*'},
    );

    final d = Dio(options);
    d.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 10)
          ..idleTimeout = const Duration(seconds: 30);
        // 采集站证书五花八门，容忍自签/过期证书（只用于读接口，不做支付类操作）。
        client.badCertificateCallback = (cert, host, port) => true;
        return client;
      },
    );
    return d;
  }

  /// 文本请求：自动识别 UTF-8 / Latin-1，并返回文本内容。
  static Future<String> text(String url, {String? referer, Map<String, String>? headers}) async {
    final resp = await dio.get<List<int>>(
      url,
      options: Options(
        headers: {
          if (referer != null && referer.isNotEmpty) 'Referer': referer,
          ...?headers,
        },
      ),
    );
    final bytes = resp.data ?? const <int>[];
    return decodeBytes(bytes);
  }

  /// 文本解码：UTF-8 优先，失败回退 Latin-1；BOM 去除。
  static String decodeBytes(List<int> bytes) {
    if (bytes.isEmpty) return '';
    String s;
    try {
      s = utf8.decode(bytes);
    } catch (_) {
      s = latin1.decode(bytes);
    }
    if (s.startsWith('\uFEFF')) s = s.substring(1);
    return s;
  }

  /// 用站点域名生成 Referer（部分采集站校验来源）。
  static String refererOf(String url) {
    try {
      final uri = Uri.parse(url);
      return '${uri.scheme}://${uri.host}/';
    } catch (_) {
      return '';
    }
  }
}
