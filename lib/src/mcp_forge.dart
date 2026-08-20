import 'dart:async';
import 'dart:io';

import 'package:dart_mcp/server.dart';
import 'package:mcp_forge/mcp_forge.dart';
import 'package:stream_channel/stream_channel.dart';

/// The main entry point for creating and running a Model Context Protocol (MCP) server.
///
/// `McpForge` orchestrates tools, resources, and prompts, providing a high-level
/// API to build MCP-compliant servers.
///
/// Example:
/// ```dart
/// void main() async {
///   final forge = McpForge(
///     name: 'example_server',
///     version: '1.0.0',
///     transport: .stdio(),
///     autoDiscover: [MyCustomTool()],
///   );
///
///   await forge.serve();
/// }
/// ```
base class McpForge {
  /// The name of the MCP server implementation.
  final String name;

  /// The version of the MCP server implementation.
  final String version;

  /// Instructions for how to use this server, which are given to the client.
  /// These may be used by the client to populate a system prompt.
  final String? instructions;

  /// Whether to enable debug logging.
  final bool debug;

  final McpTransport _transport;

  final List<McpEntity> _entities;

  /// Creates a new [McpForge] instance.
  ///
  /// * [name]: The name of your server.
  /// * [version]: The version of your server.
  /// * [instructions]: Instructions for how to use this server (hint for the LLM).
  /// * [transport]: The communication layer to use (e.g., `StdioTransport`).
  /// * [debug]: If `true`, sets the logging level to debug.
  /// * [autoDiscover]: A list of [McpEntity] (including [McpBundle]) to register.
  McpForge({
    required this.name,
    required this.version,
    this.instructions,
    required McpTransport transport,
    this.debug = false,
    List<McpEntity> autoDiscover = const [],
  }) : _transport = transport,
       _entities = _flatten([...autoDiscover]);

  static List<McpEntity> _flatten(List<McpEntity> items) {
    final result = <McpEntity>[];
    for (final item in items) {
      if (item is McpBundle) {
        result.addAll(_flatten(item.entities));
      } else {
        result.add(item);
      }
    }
    return result;
  }

  /// Starts the MCP server and begins listening for incoming connections.
  ///
  /// This method uses [runZoned] to capture and redirect `print` statements to
  /// `stderr`, ensuring that they don't interfere with the MCP protocol
  /// communication on `stdout`.
  Future<void> serve() async {
    return runZoned(
      () async {
        await for (final channel in _transport.connections) {
          _ForgeServer.fromStreamChannel(channel, this);
        }
      },
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) {
          stderr.writeln(line);
        },
      ),
    );
  }
}

/// Internal server implementation that orchestrates MCP capabilities.
///
/// This class extends [MCPServer] and mixes in support for tools, logging,
/// resources, prompts, and completions. It acts as the bridge between
/// the high-level [McpForge] configuration and the underlying [MCPServer].
final class _ForgeServer extends MCPServer
    with
        ToolsSupport,
        LoggingSupport,
        ResourcesSupport,
        PromptsSupport,
        CompletionsSupport {
  final McpForge _forge;
  late final ForgeContext _context;

  /// Creates a [_ForgeServer] from a [StreamChannel].
  _ForgeServer.fromStreamChannel(super.channel, this._forge)
    : super.fromStreamChannel(
        implementation: Implementation(
          name: _forge.name,
          version: _forge.version,
        ),
        instructions: _forge.instructions,
      ) {
    _context = ForgeContext(this);
    if (_forge.debug) {
      loggingLevel = LoggingLevel.debug;
    }
  }

  @override
  FutureOr<InitializeResult> initialize(InitializeRequest request) async {
    _registerTools();
    _registerResources();
    _registerResourceTemplates();
    _registerPrompts();

    final result = await super.initialize(request);

    // Advertise completions if we have prompts or templates.
    final hasPrompts = _forge._entities.whereType<McpPrompt>().isNotEmpty;
    final hasTemplates = _forge._entities
        .whereType<McpResourceTemplate>()
        .isNotEmpty;

    if (hasPrompts || hasTemplates) {
      result.capabilities.completions ??= Completions();
    }

    return result;
  }

  @override
  FutureOr<CompleteResult> handleComplete(CompleteRequest request) async {
    final ref = request.ref;

    if (ref.isPrompt) {
      final promptRef = PromptReference.fromMap(ref as Map<String, Object?>);
      final prompt = _forge._entities
          .whereType<McpPrompt>()
          .cast<McpPrompt?>()
          .firstWhere((p) => p?.name == promptRef.name, orElse: () => null);
      if (prompt != null) {
        return await prompt.onComplete(request);
      }
    }

    if (ref.isResource) {
      final resRef = ResourceTemplateReference.fromMap(
        ref as Map<String, Object?>,
      );
      final template = _forge._entities
          .whereType<McpResourceTemplate>()
          .cast<McpResourceTemplate?>()
          .firstWhere((t) {
            if (t == null) return false;
            return _extractParameters(t.uriTemplate, resRef.uri) != null;
          }, orElse: () => null);
      if (template != null) {
        return await template.onComplete(request);
      }
    }

    return CompleteResult(completion: Completion(values: []));
  }

  /// Registers all tools defined in the [McpForge] configuration.
  void _registerTools() {
    for (final tool in _forge._entities.whereType<McpTool>()) {
      registerTool(
        Tool(
          name: tool.name,
          description: tool.description,
          inputSchema: tool.inputSchema,
        ),
        (request) => tool.onCall(request, _context),
      );
    }
  }

  /// Registers all static resources defined in the [McpForge] configuration.
  void _registerResources() {
    for (final resource in _forge._entities.whereType<McpResource>()) {
      addResource(
        Resource(
          uri: resource.uri,
          name: resource.name,
          description: resource.description,
          mimeType: resource.mimeType,
        ),
        (_) => resource.onRead(_context),
      );
    }
  }

  /// Registers all resource templates defined in the [McpForge] configuration.
  void _registerResourceTemplates() {
    for (final template in _forge._entities.whereType<McpResourceTemplate>()) {
      addResourceTemplate(
        ResourceTemplate(
          uriTemplate: template.uriTemplate,
          name: template.name,
          description: template.description,
          mimeType: template.mimeType,
        ),
        (request) async {
          final params = _extractParameters(template.uriTemplate, request.uri);
          if (params == null) return null;
          return await template.onRead(params, _context);
        },
      );
    }
  }

  /// Registers all prompts defined in the [McpForge] configuration.
  void _registerPrompts() {
    for (final prompt in _forge._entities.whereType<McpPrompt>()) {
      addPrompt(
        Prompt(
          name: prompt.name,
          description: prompt.description,
          arguments: prompt.arguments,
        ),
        (request) => prompt.onGet(request, _context),
      );
    }
  }

  /// Helper to extract parameters from a URI based on a template.
  ///
  /// Returns a map of parameter names to values if the URI matches the template,
  /// otherwise returns `null`.
  Map<String, String>? _extractParameters(String template, String uri) {
    final paramNames = <String>[];
    final placeholderRegex = RegExp(r'\{(\w+)\}');

    final literalParts = template.split(placeholderRegex);
    final placeholderMatches = placeholderRegex.allMatches(template).toList();

    final buffer = StringBuffer('^');
    for (var i = 0; i < literalParts.length; i++) {
      buffer.write(RegExp.escape(literalParts[i]));
      if (i < placeholderMatches.length) {
        paramNames.add(placeholderMatches[i].group(1)!);
        buffer.write(r'([^/]+)');
      }
    }
    buffer.write(r'$');

    final regExp = RegExp(buffer.toString());
    final match = regExp.firstMatch(uri);
    if (match == null) return null;

    final params = <String, String>{};
    for (var i = 0; i < paramNames.length; i++) {
      params[paramNames[i]] = match.group(i + 1)!;
    }
    return params;
  }
}
