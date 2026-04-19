import 'dart:async';
import 'dart:convert';
import 'package:async/async.dart';
import 'package:dart_mcp/client.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:mcp_forge/mcp_forge.dart';
import 'package:test/test.dart';

void main() {
  group('MCP Forge Capabilities (Sampling & Roots)', () {
    late McpForge forge;
    late StreamController<String> serverToClient;
    late StreamController<String> clientToServer;
    late StreamChannel<String> serverChannel;
    late StreamChannel<String> clientChannel;

    setUp(() {
      serverToClient = StreamController<String>.broadcast();
      clientToServer = StreamController<String>.broadcast();

      serverChannel = StreamChannel<String>(
        clientToServer.stream,
        serverToClient.sink,
      );

      clientChannel = StreamChannel<String>(
        serverToClient.stream,
        clientToServer.sink,
      );

      forge = McpForge(
        name: 'TestServer',
        version: '1.0.0',
        autoDiscover: [
          TestSamplingTool(),
          TestRootsTool(),
          StarWarsSampleTool(),
          GenerateStoryTool(),
        ],
      );

      // Transform String channel to Map channel for McpForge.serve
      final mappedServerChannel = StreamChannel<Map<String, Object?>>(
        serverChannel.stream.map((s) => jsonDecode(s) as Map<String, Object?>),
        StreamSinkTransformer<Map<String, Object?>, String>.fromHandlers(
          handleData: (data, sink) => sink.add(jsonEncode(data)),
        ).bind(serverChannel.sink),
      );

      // Start server in background
      unawaited(forge.serve(channel: mappedServerChannel));
    });

    test('Server can request roots from client', () async {
      final client = _TestClient(
        Implementation(name: 'TestClient', version: '1.0.0'),
      );
      final connection = client.connectServer(clientChannel);

      // Initialize with roots capability
      await connection.initialize(
        InitializeRequest(
          protocolVersion: ProtocolVersion.v2024_11_05,
          capabilities: client.capabilities,
          clientInfo: client.implementation,
        ),
      );

      client.addRoot(
        Root(uri: 'file:///projects/star-wars', name: 'SW Project'),
      );

      final result = await connection.callTool(
        CallToolRequest(name: 'test_roots'),
      );
      final content = result.content.first;
      final text = content is TextContent ? content.text : '';

      expect(text, contains('file:///projects/star-wars'));
      expect(text, contains('SW Project'));
    });

    test('Server can request sampling (LLM) from client', () async {
      final client = _TestClient(
        Implementation(name: 'TestClient', version: '1.0.0'),
      );
      final connection = client.connectServer(clientChannel);

      await connection.initialize(
        InitializeRequest(
          protocolVersion: ProtocolVersion.v2024_11_05,
          capabilities: client.capabilities,
          clientInfo: client.implementation,
        ),
      );

      // Mock the sampling response
      client.onSample = (req, info) => CreateMessageResult(
        role: Role.assistant,
        content: TextContent(text: 'I am the client LLM response'),
        model: 'gpt-mock',
      );

      final result = await connection.callTool(
        CallToolRequest(name: 'test_sample', arguments: {'prompt': 'Hello'}),
      );
      final content = result.content.first;
      final text = content is TextContent ? content.text : '';

      expect(text, contains('gpt-mock'));
      expect(text, contains('I am the client LLM response'));
    });

    test('StarWars SampleTool test for Luke Skywalker', () async {
      final client = _TestClient(
        Implementation(name: 'TestClient', version: '1.0.0'),
      );
      final connection = client.connectServer(clientChannel);

      await connection.initialize(
        InitializeRequest(
          protocolVersion: ProtocolVersion.v2024_11_05,
          capabilities: client.capabilities,
          clientInfo: client.implementation,
        ),
      );

      // Имитируем ответ LLM (Sampling)
      client.onSample = (req, info) {
        return CreateMessageResult(
          role: Role.assistant,
          content: TextContent(
            text:
                'Люк Скайуокер — мастер-джедай и главный герой оригинальной трилогии.',
          ),
          model: 'claude-3-5-sonnet',
        );
      };

      // Вызываем наш новый инструмент
      final result = await connection.callTool(
        CallToolRequest(
          name: 'sample_llm',
          arguments: {'character': 'Luke Skywalker'},
        ),
      );

      final content = result.content.first as TextContent;
      expect(content.text, contains('Люк Скайуокер'));
      expect(content.text, contains('мастер-джедай'));
      print('\nРезультат Sampling для Люка:\n${content.text}');
    });

    test('Full GenerateStoryTool test for Luke Skywalker', () async {
      final client = _TestClient(
        Implementation(name: 'TestClient', version: '1.0.0'),
      );
      final connection = client.connectServer(clientChannel);

      await connection.initialize(
        InitializeRequest(
          protocolVersion: ProtocolVersion.v2024_11_05,
          capabilities: client.capabilities,
          clientInfo: client.implementation,
        ),
      );

      // Имитируем ответ LLM на запрос истории
      client.onSample = (req, info) {
        final prompt = (req.messages.first.content as TextContent).text;
        if (prompt.contains('Luke Skywalker')) {
          return CreateMessageResult(
            role: Role.assistant,
            content: TextContent(
              text:
                  'В далекой-далекой галактике Люк Скайуокер смотрел на закат двух солнц...',
            ),
            model: 'claude-3-5-sonnet',
          );
        }
        return CreateMessageResult(
          role: Role.assistant,
          content: TextContent(text: 'No story.'),
          model: 'mock',
        );
      };

      // Вызываем инструмент generate_story
      final result = await connection.callTool(
        CallToolRequest(
          name: 'generate_story',
          arguments: {'character': 'Luke Skywalker', 'tone': 'эпический'},
        ),
      );

      final content = result.content.first as TextContent;
      expect(content.text, contains('двух солнц'));
      print('\n--- GENERATED STORY ---\n${content.text}');
    });
  });
}

base class _TestClient extends MCPClient with RootsSupport, SamplingSupport {
  _TestClient(super.implementation);

  CreateMessageResult Function(CreateMessageRequest, Implementation)? onSample;

  @override
  FutureOr<CreateMessageResult> handleCreateMessage(
    CreateMessageRequest request,
    Implementation serverInfo,
  ) {
    if (onSample != null) return onSample!(request, serverInfo);
    throw UnimplementedError();
  }
}

base class TestRootsTool extends McpTool {
  @override
  String get name => 'test_roots';
  @override
  String get description => 'test';
  @override
  ObjectSchema get inputSchema => ObjectSchema(properties: {}, required: []);

  @override
  FutureOr<CallToolResult> onCall(
    CallToolRequest request,
    McpContext context,
  ) async {
    final roots = await context.listRoots();
    return CallToolResult(
      content: [
        TextContent(text: 'Roots: ${roots.first.uri} (${roots.first.name})'),
      ],
    );
  }
}

base class TestSamplingTool extends McpTool {
  @override
  String get name => 'test_sample';
  @override
  String get description => 'test';
  @override
  ObjectSchema get inputSchema => ObjectSchema(
    properties: {'prompt': Schema.string(description: 'p')},
    required: ['prompt'],
  );

  @override
  FutureOr<CallToolResult> onCall(
    CallToolRequest request,
    McpContext context,
  ) async {
    final res = await context.sample(
      CreateMessageRequest(
        messages: [
          SamplingMessage(
            role: Role.user,
            content: TextContent(text: 'test'),
          ),
        ],
        maxTokens: 10,
      ),
    );
    final content = res.content;
    final responseText = content is TextContent ? content.text : '[No text]';
    return CallToolResult(
      content: [TextContent(text: 'Model: ${res.model}, Text: $responseText')],
    );
  }
}

base class StarWarsSampleTool extends McpTool {
  @override
  String get name => 'sample_llm';

  @override
  String get description => 'Генерирует историю о персонаже через Sampling';

  @override
  ObjectSchema get inputSchema => ObjectSchema(
    properties: {'character': Schema.string(description: 'Имя персонажа')},
    required: ['character'],
  );

  @override
  FutureOr<CallToolResult> onCall(
    CallToolRequest request,
    McpContext context,
  ) async {
    final character = request.arguments?['character'];

    // Вызываем Sampling
    final res = await context.sample(
      CreateMessageRequest(
        messages: [
          SamplingMessage(
            role: Role.user,
            content: TextContent(
              text: 'Расскажи интересный факт о персонаже: $character',
            ),
          ),
        ],
        maxTokens: 50,
      ),
    );

    final text = res.content is TextContent
        ? (res.content as TextContent).text
        : 'Нет данных';

    return CallToolResult(
      content: [TextContent(text: 'Инструмент получил от LLM: $text')],
    );
  }
}

base class GenerateStoryTool extends McpTool {
  @override
  String get name => 'generate_story';
  @override
  String get description => 'Генерирует эпическую историю через Sampling';

  @override
  ObjectSchema get inputSchema => ObjectSchema(
    properties: {
      'character': Schema.string(description: 'Имя персонажа'),
      'tone': Schema.string(description: 'Тон'),
    },
    required: ['character'],
  );

  @override
  FutureOr<CallToolResult> onCall(
    CallToolRequest request,
    McpContext context,
  ) async {
    final character = request.arguments?['character'];
    final tone = request.arguments?['tone'] ?? 'эпический';

    final res = await context.sample(
      CreateMessageRequest(
        messages: [
          SamplingMessage(
            role: Role.user,
            content: TextContent(
              text: 'Напиши историю в тоне "$tone" про персонажа: $character',
            ),
          ),
        ],
        maxTokens: 100,
      ),
    );

    final story = (res.content as TextContent).text;
    return CallToolResult(
      content: [TextContent(text: 'Архивариус вещает:\n\n$story')],
    );
  }
}
