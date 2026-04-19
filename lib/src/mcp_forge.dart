import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:async/async.dart';
import 'package:dart_mcp/server.dart';
import 'package:dart_mcp/stdio.dart';
import 'package:mcp_forge/src/mcp_bundle.dart';
import 'package:mcp_forge/src/mcp_context.dart';
import 'package:mcp_forge/src/mcp_entity.dart';
import 'package:mcp_forge/src/mcp_prompt.dart';
import 'package:mcp_forge/src/mcp_resource.dart';
import 'package:mcp_forge/src/mcp_resource_template.dart';
import 'package:mcp_forge/src/mcp_tool.dart';
import 'package:stream_channel/stream_channel.dart';

base class McpForge {
  final String name;
  final String version;
  final bool debug;
  final List<McpTool> tools;
  final List<McpResource> resources;
  final List<McpResourceTemplate> resourceTemplates;
  final List<McpPrompt> prompts;

  McpForge({
    required this.name,
    required this.version,
    List<McpTool> tools = const [],
    List<McpResource> resources = const [],
    List<McpResourceTemplate> resourceTemplates = const [],
    List<McpPrompt> prompts = const [],
    this.debug = false,
    List<McpEntity> autoDiscover = const [],
  }) : tools = [...tools, ..._flatten(autoDiscover).whereType<McpTool>()],
       resources = [
         ...resources,
         ..._flatten(autoDiscover).whereType<McpResource>(),
       ],
       resourceTemplates = [
         ...resourceTemplates,
         ..._flatten(autoDiscover).whereType<McpResourceTemplate>(),
       ],
       prompts = [...prompts, ..._flatten(autoDiscover).whereType<McpPrompt>()];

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

  /// Starts the server. Defaults to stdio, but can take a custom [channel] for testing.
  Future<void> serve({StreamChannel<Map<String, Object?>>? channel}) async {
    return runZoned(
      () async {
        final StreamChannel<String> stringChannel;

        if (channel == null) {
          stringChannel = stdioChannel(input: stdin, output: stdout);
        } else {
          stringChannel = StreamChannel<String>(
            channel.stream.map((m) => jsonEncode(m)),
            StreamSinkTransformer<String, Map<String, Object?>>.fromHandlers(
              handleData: (data, sink) =>
                  sink.add(jsonDecode(data) as Map<String, Object?>),
            ).bind(channel.sink),
          );
        }

        final server = _ForgeServer.fromStreamChannel(stringChannel, this);
        return server.done;
      },
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) {
          stderr.writeln(line);
        },
      ),
    );
  }
}

/// Internal server implementation that orchestrates MCP capabilities
final class _ForgeServer extends MCPServer
    with
        ToolsSupport,
        LoggingSupport,
        ResourcesSupport,
        PromptsSupport,
        CompletionsSupport {
  final McpForge _forge;
  late final ForgeContext _context;

  _ForgeServer.fromStreamChannel(StreamChannel<String> channel, this._forge)
    : super.fromStreamChannel(
        channel,
        implementation: Implementation(
          name: _forge.name,
          version: _forge.version,
        ),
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

    // ResourcesSupport already sets listChanged and subscribe to true if mixed in.
    // We only need to ensure completions are advertised if we have prompts or templates.
    if (_forge.prompts.isNotEmpty || _forge.resourceTemplates.isNotEmpty) {
      if (result.capabilities.completions == null) {
        result.capabilities.completions = Completions();
      }
    }

    return result;
  }

  @override
  FutureOr<CompleteResult> handleComplete(CompleteRequest request) async {
    final ref = request.ref;

    if (ref.isPrompt) {
      final promptRef = PromptReference.fromMap(ref as Map<String, Object?>);
      final prompt = _forge.prompts.cast<McpPrompt?>().firstWhere(
        (p) => p?.name == promptRef.name,
        orElse: () => null,
      );
      if (prompt != null) {
        return await prompt.onComplete(request);
      }
    }

    if (ref.isResource) {
      final resRef = ResourceReference.fromMap(ref as Map<String, Object?>);
      final template = _forge.resourceTemplates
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

  void _registerTools() {
    for (final tool in _forge.tools) {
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

  void _registerResources() {
    for (final resource in _forge.resources) {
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

  void _registerResourceTemplates() {
    for (final template in _forge.resourceTemplates) {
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

  void _registerPrompts() {
    for (final prompt in _forge.prompts) {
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

  Map<String, String>? _extractParameters(String template, String uri) {
    final paramNames = <String>[];
    final regExpSource = template.replaceAllMapped(RegExp(r'\{(\w+)\}'), (
      match,
    ) {
      paramNames.add(match.group(1)!);
      return r'([^/]+)';
    });

    final regExp = RegExp('^$regExpSource\$');
    final match = regExp.firstMatch(uri);
    if (match == null) return null;

    final params = <String, String>{};
    for (var i = 0; i < paramNames.length; i++) {
      params[paramNames[i]] = match.group(i + 1)!;
    }
    return params;
  }
}
