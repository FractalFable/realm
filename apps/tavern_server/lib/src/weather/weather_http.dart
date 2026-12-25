import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'weather_provider.dart';

/// Asks a weather service for [url]. Throws only a [WeatherException].
Future<http.Response> askWeather(
  http.Client client,
  Uri url, {
  required Map<String, String> headers,
  required Duration timeout,
}) async {
  try {
    return await client.get(url, headers: headers).timeout(timeout);
  } on http.ClientException {
    throw WeatherException('${url.host} cannot be reached.');
  } on IOException {
    // Such as a certificate that is not valid, which http passes on as it is.
    throw WeatherException('${url.host} cannot be reached.');
  } on FormatException {
    // Such as a compressed answer that is damaged.
    throw WeatherException('${url.host} sent no forecast.');
  } on TimeoutException {
    throw WeatherException('${url.host} did not answer in time.');
  }
}
