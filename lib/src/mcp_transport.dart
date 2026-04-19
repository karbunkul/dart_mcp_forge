import 'dart:async';
import 'package:stream_channel/stream_channel.dart';
import 'transports/transports.dart';

/// Abstract interface for MCP transport.
///
/// Transport handles the communication layer between MCP clients and servers.
/// It provides a stream of [StreamChannel]s representing individual connections.
abstract class McpTransport {
  McpTransport();

  /// Stream of incoming connections.
  ///
  /// Each connection is represented as a [StreamChannel] of strings.
  Stream<StreamChannel<String>> get connections;

  /// Closes the transport and releases any allocated resources.
  Future<void> close();

  /// Creates a standard transport using stdio.
  ///
  /// This is typically used for local MCP servers started by a client.
  ///
  /// Example:
  /// ```dart
  /// final transport = McpTransport.stdio();
  /// ```
  factory McpTransport.stdio() = McpStdioTransport;

  /// Creates an HTTP transport using Server-Sent Events (SSE) for downstream
  /// and HTTP POST for upstream.
  ///
  /// [address] can be an [InternetAddress] or a [String].
  ///
  /// Example:
  /// ```dart
  /// final transport = McpTransport.sse('localhost', 8080);
  /// ```
  factory McpTransport.sse(
    dynamic address,
    int port, {
    String ssePath,
    String messagePath,
  }) = McpSseTransport;
}
