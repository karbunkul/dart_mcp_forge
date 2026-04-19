import 'dart:async';

import 'package:dart_mcp/server.dart';

import 'package:mcp_forge/src/mcp_entity.dart';
import 'package:mcp_forge/src/mcp_context.dart';

/// Declarative tool definition
abstract base class McpTool implements McpEntity {
  String get name;
  String get description;
  ObjectSchema get inputSchema;

  FutureOr<CallToolResult> onCall(CallToolRequest request, McpContext context);

  /// Called for argument completions.
  FutureOr<CompleteResult> onComplete(CompleteRequest request) =>
      CompleteResult(completion: Completion(values: [], hasMore: false));
}
