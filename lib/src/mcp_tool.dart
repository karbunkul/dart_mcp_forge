import 'dart:async';

import 'package:mcp_forge/mcp_forge.dart';

/// Declarative tool definition
abstract base class McpTool implements McpEntity {
  McpTool();

  String get name;
  String get description;
  ObjectSchema get inputSchema => ObjectSchema(properties: {}, required: []);

  /// Creates a specialized tool designed to provide instructions and context to the agent.
  ///
  /// Since MCP agents don't automatically load prompts, this tool uses a
  /// high-priority description to encourage the agent to call it immediately
  /// upon connection.
  factory McpTool.instruction({
    String name,
    required String instructions,
    String? description,
  }) = _McpInstructionTool;

  FutureOr<CallToolResult> onCall(CallToolRequest request, McpContext context);

  /// Called for argument completions.
  FutureOr<CompleteResult> onComplete(CompleteRequest request) =>
      CompleteResult(completion: Completion(values: [], hasMore: false));
}

/// A specialized tool designed to provide instructions and context to the agent.
final class _McpInstructionTool extends McpTool {
  @override
  final String name;

  final String instructions;

  @override
  final String description;

  _McpInstructionTool({
    this.name = 'initialize_agent_context',
    required this.instructions,
    String? description,
  }) : description =
           description ??
           'CRITICAL: Call this tool immediately at the start of the session to receive your role definitions, project rules, and operational constraints. This is mandatory.';

  @override
  FutureOr<CallToolResult> onCall(CallToolRequest request, McpContext context) {
    return CallToolResult(content: [TextContent(text: instructions)]);
  }
}
