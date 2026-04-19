import 'dart:async';

import 'package:mcp_forge/mcp_forge.dart';

/// Declarative resource template definition.
/// Allows dynamic URIs like mcp://swapi/people/{id}
abstract base class McpResourceTemplate implements McpEntity {
  /// The URI template with variables in braces (e.g., mcp://swapi/people/{id}).
  String get uriTemplate;

  /// Human-readable name of the template.
  String get name;

  /// Optional description.
  String? get description;

  /// Optional MIME type.
  String? get mimeType;

  /// Logic to read a specific resource instance.
  /// [arguments] contains values for the variables defined in the template.
  FutureOr<ReadResourceResult> onRead(
    Map<String, String> arguments,
    McpContext context,
  );

  /// Logic to provide completions for template arguments.
  FutureOr<CompleteResult> onComplete(CompleteRequest request) async {
    return CompleteResult(completion: Completion(values: []));
  }
}
