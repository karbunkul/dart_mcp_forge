import 'dart:async';

import 'package:dart_mcp/server.dart';

/// Context provided to MCP handlers to access client-side capabilities
/// like Sampling and Roots.
abstract interface class McpContext {
  /// Request the client to sample an LLM.
  Future<CreateMessageResult> sample(CreateMessageRequest request);

  /// List the root paths provided by the client.
  Future<List<Root>> listRoots();

  /// Whether the client supports roots.
  bool get supportsRoots;

  /// Whether the client supports sampling (createMessage).
  bool get supportsSampling;

  /// Log a message to the client.
  void log(LoggingLevel level, Object data, {String? logger});
}

/// Internal implementation of [McpContext] that wraps a [_ForgeServer].
class ForgeContext implements McpContext {
  final MCPServer _server;

  ForgeContext(this._server);

  @override
  Future<CreateMessageResult> sample(CreateMessageRequest request) {
    return _server.createMessage(request);
  }

  @override
  Future<List<Root>> listRoots() async {
    final result = await _server.listRoots();
    return result.roots;
  }

  @override
  bool get supportsRoots => _server.clientCapabilities.roots != null;

  @override
  bool get supportsSampling => _server.clientCapabilities.sampling != null;

  @override
  void log(LoggingLevel level, Object data, {String? logger}) {
    final server = _server;
    if (server is LoggingSupport) {
      server.log(level, data, logger: logger);
    }
  }
}
