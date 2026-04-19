# mcp_forge

Минимальный пример MCP-сервера на Dart с использованием `dart_mcp`.

## Пример сервера (1 tool)

Файл: `example/mcp_server.dart`

Что делает пример:
- поднимает MCP-сервер по stdio;
- регистрирует один tool: `echo`;
- tool принимает `{ "text": "..." }` и возвращает тот же текст.

## Запуск

```bash
dart pub get
dart run example/mcp_server.dart
```

Дальше этот процесс можно подключать как MCP server transport (stdio) из совместимого клиента.
