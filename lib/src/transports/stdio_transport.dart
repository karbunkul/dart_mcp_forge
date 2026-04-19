part of 'transports.dart';

/// A transport implementation that uses standard input and output (stdio) streams.
///
/// This transport is typically used for command-line tools and local MCP servers.
///
/// Example:
/// ```dart
/// final transport = McpStdioTransport();
/// ```
final class McpStdioTransport implements McpTransport {
  final _controller = StreamController<StreamChannel<String>>();
  bool _isClosed = false;

  /// Creates a new [McpStdioTransport].
  McpStdioTransport() {
    // In stdio, there is only one "connection" that lives until the process ends.
    _controller.add(stdioChannel(input: stdin, output: stdout));
  }

  @override
  /// A stream of [StreamChannel] connections.
  ///
  /// For stdio transport, this yields a single connection that remains
  /// active until the process terminates or [close] is called.
  Stream<StreamChannel<String>> get connections => _controller.stream;

  @override
  /// Closes the transport and its internal stream controller.
  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    await _controller.close();
  }
}
