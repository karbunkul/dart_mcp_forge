import 'dart:async';
import 'package:dart_mcp/server.dart';

import 'package:mcp_forge/src/mcp_entity.dart';
import 'package:mcp_forge/src/mcp_context.dart';

/// Declarative prompt definition for MCP Forge.
/// Prompts are templates that guide the AI on how to use tools and resources.
abstract base class McpPrompt implements McpEntity {
  /// The name of the prompt (how it appears in the UI).
  String get name;

  /// A description of what this prompt does.
  String? get description;

  /// Optional arguments that the user can provide to the prompt.
  List<PromptArgument>? get arguments;

  /// Logic to generate the prompt messages.
  FutureOr<GetPromptResult> onGet(GetPromptRequest request, McpContext context);

  /// Provides completion suggestions for prompt arguments.
  FutureOr<CompleteResult> onComplete(CompleteRequest request) =>
      CompleteResult(completion: Completion(values: []));
}
