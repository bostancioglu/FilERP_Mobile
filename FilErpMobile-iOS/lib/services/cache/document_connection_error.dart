import 'dart:async';
import 'dart:io';

import 'package:http/http.dart';

bool isDocumentConnectionError(Object error) =>
    error is ClientException ||
    error is SocketException ||
    error is TimeoutException;
