part of 'transports.dart';

/// HTTP transport for MCP server (SSE + POST).
///
/// Implements the MCP over SSE specification.
final class McpSseTransport extends McpTransport {
  /// The address to bind the server to (e.g., '0.0.0.0' or InternetAddress.anyIPv4).
  final dynamic address;

  /// The port to listen on.
  final int port;

  /// The path for the SSE endpoint (default: /sse).
  final String ssePath;

  /// The path for the message (POST) endpoint (default: /messages).
  final String messagePath;

  HttpServer? _server;
  final _activeConnections = <String, _SseConnection>{};

  McpSseTransport(
    this.address,
    this.port, {
    this.ssePath = '/sse',
    this.messagePath = '/messages',
  });

  @override
  Stream<StreamChannel<String>> get connections async* {
    _server = await HttpServer.bind(address, port);
    _server!.idleTimeout = null;
    stderr.writeln('HTTP Transport listening on http://$address:$port$ssePath');

    final controller = StreamController<StreamChannel<String>>();

    _server!.listen((request) {
      runZonedGuarded(
        () => _handleRequest(request, controller),
        (e, st) => stderr.writeln('ERROR in request handling: $e\n$st'),
      );
    });

    yield* controller.stream;
  }

  String _norm(String p) {
    var s = p.trim();
    if (!s.startsWith('/')) s = '/$s';
    if (s.endsWith('/') && s.length > 1) s = s.substring(0, s.length - 1);
    return s;
  }

  void _handleRequest(
    HttpRequest request,
    StreamController<StreamChannel<String>> controller,
  ) async {
    final method = request.method.toUpperCase();
    final uriPath = request.uri.path;
    final path = _norm(uriPath);
    final targetSse = _norm(ssePath);
    final targetMsg = _norm(messagePath);

    final response = request.response;

    // CORS - set for ALL requests including OPTIONS
    final origin = request.headers.value('origin') ?? '*';
    response.headers.set('Access-Control-Allow-Origin', origin);
    response.headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    response.headers.set(
      'Access-Control-Allow-Headers',
      'Content-Type, Authorization, X-Requested-With, mcp-protocol-version, last-event-id',
    );
    if (origin != '*') {
      response.headers.set('Access-Control-Allow-Credentials', 'true');
    }
    response.headers.set('Access-Control-Expose-Headers', '*');
    response.headers.set('Access-Control-Max-Age', '86400');

    if (method == 'OPTIONS') {
      response.statusCode = HttpStatus.ok;
      await response.close();
      return;
    }

    stderr.writeln('DEBUG: $method $uriPath');

    try {
      if (path == targetSse && method == 'GET') {
        await _handleSse(request, controller);
        return;
      }

      if ((path == targetMsg || path == targetSse) && method == 'POST') {
        await _handleMessage(request);
        return;
      }

      // Root / Discovery
      response.headers.contentType = ContentType.json;
      response.statusCode = HttpStatus.ok;
      response.write(
        jsonEncode({
          'name': 'MCP Forge Server',
          'sse': ssePath,
          'messages': messagePath,
        }),
      );
      await response.close();
    } catch (e, st) {
      stderr.writeln('ERROR handling $method $uriPath: $e\n$st');
      try {
        response.statusCode = HttpStatus.internalServerError;
        await response.close();
      } catch (_) {}
    }
  }

  Future<void> _handleSse(
    HttpRequest request,
    StreamController<StreamChannel<String>> controller,
  ) async {
    final response = request.response;
    response.bufferOutput = false;

    response.statusCode = HttpStatus.ok;
    response.headers.set(
      HttpHeaders.contentTypeHeader,
      'text/event-stream; charset=utf-8',
    );
    response.headers.set('Cache-Control', 'no-cache, no-transform');
    response.headers.set('Connection', 'keep-alive');
    response.headers.set('X-Accel-Buffering', 'no');

    final sessionId = DateTime.now().microsecondsSinceEpoch.toString();
    stderr.writeln('DEBUG: [SSE] New Session: $sessionId');

    final host = request.headers.value('host') ?? 'localhost:$port';
    final scheme = request.requestedUri.scheme;
    final endpointUri =
        '$scheme://$host${_norm(messagePath)}?sessionId=$sessionId';

    stderr.writeln('DEBUG: [SSE] Sending endpoint: $endpointUri');

    response.write('event: endpoint\ndata: $endpointUri\n\n');
    await response.flush();

    final connection = _SseConnection(response, sessionId);
    _activeConnections[sessionId] = connection;
    controller.add(StreamChannel<String>(connection.stream, connection.sink));

    final heartbeat = Timer.periodic(const Duration(seconds: 15), (timer) {
      try {
        response.write(': heartbeat\n\n');
        response.flush();
      } catch (_) {
        timer.cancel();
      }
    });

    try {
      await response.done;
    } finally {
      heartbeat.cancel();
      stderr.writeln('DEBUG: [SSE] Session closed: $sessionId');
      _activeConnections.remove(sessionId);
      connection.close();
    }
  }

  Future<void> _handleMessage(HttpRequest request) async {
    final sessionId = request.uri.queryParameters['sessionId'];
    final connection = _activeConnections[sessionId];

    if (connection == null) {
      stderr.writeln('DEBUG: [POST] No session found for: $sessionId');
      request.response.statusCode = HttpStatus.unauthorized;
      await request.response.close();
      return;
    }

    try {
      final body = await utf8.decodeStream(request);
      if (body.trim().isNotEmpty) {
        stderr.writeln(
          'DEBUG: [POST] Received from $sessionId: ${body.length} bytes',
        );
        connection.receive(body);
      }
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write('{}');
    } catch (e) {
      stderr.writeln('DEBUG: [POST] Error: $e');
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write(jsonEncode({'error': e.toString()}));
    } finally {
      await request.response.close();
    }
  }

  @override
  Future<void> close() async {
    await _server?.close();
    for (final c in _activeConnections.values) {
      c.close();
    }
    _activeConnections.clear();
  }
}

class _SseConnection {
  final HttpResponse response;
  final String sessionId;
  final _incoming = StreamController<String>(sync: true);
  final _outgoing = StreamController<String>(sync: true);

  _SseConnection(this.response, this.sessionId) {
    _outgoing.stream.listen((data) {
      try {
        stderr.writeln(
          'DEBUG: [SSE] Sending to $sessionId: ${data.length} bytes',
        );
        response.write('event: message\n');
        // Split by lines and send each as a 'data:' field.
        // Even empty lines are sent to maintain integrity.
        for (final line in data.split('\n')) {
          response.write('data: $line\n');
        }
        response.write('\n');
        response.flush();
      } catch (e) {
        stderr.writeln('DEBUG: [SSE] Send error to $sessionId: $e');
      }
    });
  }

  Stream<String> get stream => _incoming.stream;
  StreamSink<String> get sink => _outgoing.sink;
  void receive(String data) => _incoming.add(data);
  void close() {
    _incoming.close();
    _outgoing.close();
  }
}
