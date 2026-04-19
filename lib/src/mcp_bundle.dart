import 'package:mcp_forge/src/mcp_entity.dart';

/// A logical grouping of MCP entities (Tools, Resources, Prompts, or even other Bundles)
class McpBundle implements McpEntity {
  final List<McpEntity> entities;

  McpBundle(this.entities);
}
