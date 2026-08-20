import 'package:flutter/foundation.dart';

enum ArtifactKind {
  dump,
  keys,
  trace,
  capture,
  dictionary,
  image,
  report,
  file,
}

@immutable
class ToolArtifact {
  const ToolArtifact({
    required this.id,
    required this.relativePath,
    required this.name,
    required this.kind,
    required this.bytes,
    required this.modifiedAt,
  });

  final String id;
  final String relativePath;
  final String name;
  final ArtifactKind kind;
  final int bytes;
  final DateTime modifiedAt;
}
