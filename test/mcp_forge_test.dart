import 'dart:async';
import 'package:mcp_forge/mcp_forge.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';

void main() {
  group('McpForge Unit Tests', () {
    late StreamController<Map<String, Object?>> clientToServer;
    late StreamController<Map<String, Object?>> serverToClient;
    late StreamChannel<Map<String, Object?>> serverChannel;
    late StreamChannel<Map<String, Object?>> clientChannel;

    setUp(() {
      clientToServer = StreamController<Map<String, Object?>>.broadcast();
      serverToClient = StreamController<Map<String, Object?>>.broadcast();

      // Channel for the server
      serverChannel = StreamChannel(clientToServer.stream, serverToClient.sink);

      // Channel for simulating the client
      clientChannel = StreamChannel(serverToClient.stream, clientToServer.sink);
    });

    tearDown(() {
      clientToServer.close();
      serverToClient.close();
    });

    /// Helper to perform MCP initialization sequence
    Future<void> performHandshake() async {
      clientChannel.sink.add({
        'jsonrpc': '2.0',
        'id': 'init-1',
        'method': 'initialize',
        'params': {
          'protocolVersion': '2024-11-05',
          'capabilities': {},
          'clientInfo': {'name': 'test', 'version': '1'},
        },
      });

      // Wait for initialize response
      await clientChannel.stream.firstWhere((m) => m['id'] == 'init-1');

      // Send initialized notification
      clientChannel.sink.add({
        'jsonrpc': '2.0',
        'method': 'notifications/initialized',
      });
    }

    test('Server correctly initializes and registers capabilities', () async {
      final forge = McpForge(
        name: 'TestServer',
        version: '1.0.0',
        tools: [_MockTool()],
        resources: [_MockResource()],
        prompts: [_MockPrompt()],
      );

      unawaited(forge.serve(channel: serverChannel));

      clientChannel.sink.add({
        'jsonrpc': '2.0',
        'id': '1',
        'method': 'initialize',
        'params': {
          'protocolVersion': '2024-11-05',
          'capabilities': {},
          'clientInfo': {'name': 'test-client', 'version': '1.0.0'},
        },
      });

      final response = await clientChannel.stream.firstWhere(
        (m) => m['id'] == '1',
      );
      final result = response['result'] as Map?;
      expect(result, isNotNull, reason: 'Initialize response missing result');
      final capabilities = result!['capabilities'] as Map;

      expect(capabilities.containsKey('tools'), isTrue);
      expect(capabilities.containsKey('resources'), isTrue);
      expect(capabilities.containsKey('prompts'), isTrue);
    });

    test('Tool can be listed and called', () async {
      final forge = McpForge(
        name: 'TestServer',
        version: '1.0.0',
        tools: [_MockTool()],
      );

      unawaited(forge.serve(channel: serverChannel));
      await performHandshake();

      // List tools
      clientChannel.sink.add({
        'jsonrpc': '2.0',
        'id': 'list-tools',
        'method': 'tools/list',
      });

      final listResponse = await clientChannel.stream.firstWhere(
        (m) => m['id'] == 'list-tools',
      );
      final result = listResponse['result'] as Map?;
      expect(
        result,
        isNotNull,
        reason:
            'Server returned null result for tools/list. Check initialization.',
      );

      final tools = result!['tools'] as List;
      expect(tools[0]['name'], equals('test_tool'));

      // Call tool
      clientChannel.sink.add({
        'jsonrpc': '2.0',
        'id': 'call-tool',
        'method': 'tools/call',
        'params': {
          'name': 'test_tool',
          'arguments': {'input': 'hello'},
        },
      });

      final callResponse = await clientChannel.stream.firstWhere(
        (m) => m['id'] == 'call-tool',
      );
      final callResult = callResponse['result'] as Map;
      final content = callResult['content'] as List;
      expect(content[0]['text'], contains('Received: hello'));
    });

    test('Resource can be listed and read', () async {
      final forge = McpForge(
        name: 'TestServer',
        version: '1.0.0',
        resources: [_MockResource()],
      );

      unawaited(forge.serve(channel: serverChannel));
      await performHandshake();

      // List resources
      clientChannel.sink.add({
        'jsonrpc': '2.0',
        'id': 'list-res',
        'method': 'resources/list',
      });

      final listResponse = await clientChannel.stream.firstWhere(
        (m) => m['id'] == 'list-res',
      );
      final result = listResponse['result'] as Map?;
      expect(result, isNotNull);

      final resources = result!['resources'] as List;
      expect(resources[0]['uri'], equals('mcp://test/res'));

      // Read resource
      clientChannel.sink.add({
        'jsonrpc': '2.0',
        'id': 'read-res',
        'method': 'resources/read',
        'params': {'uri': 'mcp://test/res'},
      });

      final readResponse = await clientChannel.stream.firstWhere(
        (m) => m['id'] == 'read-res',
      );
      final readResult = readResponse['result'] as Map;
      final contents = readResult['contents'] as List;
      expect(contents[0]['text'], equals('Mock Content'));
    });

    test('Prompt can be listed and retrieved', () async {
      final forge = McpForge(
        name: 'TestServer',
        version: '1.0.0',
        prompts: [_MockPrompt()],
      );

      unawaited(forge.serve(channel: serverChannel));
      await performHandshake();

      // List prompts
      clientChannel.sink.add({
        'jsonrpc': '2.0',
        'id': 'list-prompts',
        'method': 'prompts/list',
      });

      final listResponse = await clientChannel.stream.firstWhere(
        (m) => m['id'] == 'list-prompts',
      );
      final result = listResponse['result'] as Map?;
      expect(result, isNotNull);

      final prompts = result!['prompts'] as List;
      expect(prompts[0]['name'], equals('test_prompt'));

      // Get prompt
      clientChannel.sink.add({
        'jsonrpc': '2.0',
        'id': 'get-prompt',
        'method': 'prompts/get',
        'params': {
          'name': 'test_prompt',
          'arguments': {'arg': 'val'},
        },
      });

      final getResponse = await clientChannel.stream.firstWhere(
        (m) => m['id'] == 'get-prompt',
      );
      final getResult = getResponse['result'] as Map;
      final messages = getResult['messages'] as List;
      expect(messages[0]['content']['text'], contains('Prompt for val'));
    });
  });
}

base class _MockTool extends McpTool {
  @override
  String get name => 'test_tool';
  @override
  String get description => 'Test description';
  @override
  ObjectSchema get inputSchema =>
      ObjectSchema(properties: {'input': Schema.string()});

  @override
  FutureOr<CallToolResult> onCall(CallToolRequest request, McpContext context) {
    final input = request.arguments?['input'];
    return CallToolResult(content: [TextContent(text: 'Received: $input')]);
  }
}

base class _MockResource extends McpResource {
  @override
  String get uri => 'mcp://test/res';
  @override
  String get name => 'Test Resource';
  @override
  String? get description => 'Desc';
  @override
  String? get mimeType => 'text/plain';

  @override
  FutureOr<ReadResourceResult> onRead(McpContext context) {
    return ReadResourceResult(
      contents: [TextResourceContents(uri: uri, text: 'Mock Content')],
    );
  }
}

base class _MockPrompt extends McpPrompt {
  @override
  String get name => 'test_prompt';
  @override
  String? get description => 'Desc';
  @override
  List<PromptArgument>? get arguments => [
    PromptArgument(name: 'arg', required: true),
  ];

  @override
  FutureOr<GetPromptResult> onGet(
    GetPromptRequest request,
    McpContext context,
  ) {
    final arg = request.arguments?['arg'];
    return GetPromptResult(
      messages: [
        PromptMessage(
          role: Role.user,
          content: TextContent(text: 'Prompt for $arg'),
        ),
      ],
    );
  }
}
