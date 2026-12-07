import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:jose/jose.dart'; // for JWT signing

class VertoAPI {
  // 🌍 Sandbox Base URL
  static const _baseUrl = 'https://sandbox.vertofx.com/api/v1';

  // 🔑 Replace with your Verto sandbox credentials
  static const _clientId = 'YOUR_CLIENT_ID_FROM_VERTO_DASHBOARD';
static const _privateKey = '''
-----BEGIN RSA PRIVATE KEY-----
MIIEowIBAAKCAQEA...
...your key continues...
...QIDAQAB
-----END RSA PRIVATE KEY-----
''';


  /// STEP 1️⃣ Generate JWT and exchange it for access token
  static Future<String?> _generateAccessToken() async {
    try {
      final now = DateTime.now();
      final claims = JsonWebTokenClaims.fromJson({
        'iss': _clientId,
        'sub': _clientId,
        'aud': 'https://sandbox.vertofx.com/api/v1/auth/token/',
        'exp': now.add(Duration(minutes: 5)).millisecondsSinceEpoch ~/ 1000,
        'iat': now.millisecondsSinceEpoch ~/ 1000,
      });

      // ✅ Load the RSA private key (no keyOperations)
      final key = JsonWebKey.fromPem(_privateKey);

      // ✅ Build and sign JWT
      final builder = JsonWebSignatureBuilder()
        ..jsonContent = claims.toJson()
        ..addRecipient(key, algorithm: 'RS256');

      final jws = builder.build();
      final jwt = jws.toCompactSerialization();

      // ✅ Exchange JWT for Bearer token
      final response = await http.post(
        Uri.parse('https://sandbox.vertofx.com/api/v1/auth/token/'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'client_assertion': jwt}),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        print('✅ Verto Sandbox token obtained successfully');
        return data['access'];
      } else {
        print('❌ Failed to obtain token: ${response.statusCode}');
        print(response.body);
      }
    } catch (e) {
      print('⚠️ JWT signing or token fetch error: $e');
    }
    return null;
  }

  /// STEP 2️⃣ Fetch live exchange rate
  static Future<Map<String, dynamic>?> getLiveRate({
    required String fromCurrency,
    required String toCurrency,
  }) async {
    final token = await _generateAccessToken();
    if (token == null) {
      print('⚠️ Cannot fetch rate — token generation failed.');
      return null;
    }

    final url = Uri.parse('$_baseUrl/rates?from=$fromCurrency&to=$toCurrency');
    final response = await http.get(
      url,
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      print('💱 Live rate fetched successfully: $data');
      return data;
    } else {
      print('❌ Failed to fetch rate: ${response.statusCode}');
      print(response.body);
      return null;
    }
  }
}
