import 'dart:async';
import 'dart:io';
import 'package:dart_mcp/stdio.dart';
import 'package:stream_channel/stream_channel.dart';

/// Абстрактный интерфейс для транспорта MCP.
abstract base class McpTransport {
  /// Поток входящих подключений.
  Stream<StreamChannel<String>> get connections;

  /// Закрывает транспорт и освобождает ресурсы.
  Future<void> close();

  /// Создает стандартный транспорт через stdio.
  factory McpTransport.stdio() = McpStdioTransport;
}

/// Реализация транспорта через стандартные потоки ввода-вывода.
base class McpStdioTransport implements McpTransport {
  final _controller = StreamController<StreamChannel<String>>();
  bool _isClosed = false;

  McpStdioTransport() {
    // В stdio у нас всего одно "подключение", которое живет до конца процесса
    _controller.add(stdioChannel(input: stdin, output: stdout));
  }

  @override
  Stream<StreamChannel<String>> get connections => _controller.stream;

  @override
  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    await _controller.close();
  }
}
