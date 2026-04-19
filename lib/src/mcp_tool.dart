import 'dart:async';

import 'package:mcp_forge/mcp_forge.dart';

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
