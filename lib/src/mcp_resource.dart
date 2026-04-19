import 'dart:async';

import 'package:mcp_forge/mcp_forge.dart';

/// Declarative resource definition for MCP Forge.
/// Resources are "nouns" - data that the AI can read.
abstract base class McpResource implements McpEntity {
  /// Unique identifier for the resource (e.g., mcp://system/logs).
  String get uri;

  /// Human-readable name of the resource.
  String get name;

  /// Optional description for the AI to understand what this resource contains.
  String? get description;

  /// Optional MIME type (e.g., text/plain, application/json).
  String? get mimeType;

  /// Logic to read the resource content.
  FutureOr<ReadResourceResult> onRead(McpContext context);
}
