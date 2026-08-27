class BlockStats {
  final int blocked;
  final int allowed;
  final int queries;
  final DateTime since;

  const BlockStats({
    required this.blocked,
    required this.allowed,
    required this.queries,
    required this.since,
  });

  factory BlockStats.empty() => BlockStats(
        blocked: 0,
        allowed: 0,
        queries: 0,
        since: DateTime.now(),
      );

  factory BlockStats.fromMap(Map<String, dynamic> m) => BlockStats(
        blocked: (m['blocked'] as num?)?.toInt() ?? 0,
        allowed: (m['allowed'] as num?)?.toInt() ?? 0,
        queries: (m['queries'] as num?)?.toInt() ?? 0,
        since: DateTime.fromMillisecondsSinceEpoch(
          (m['sinceEpochMs'] as num?)?.toInt() ??
              DateTime.now().millisecondsSinceEpoch,
        ),
      );

  double get blockRate => queries == 0 ? 0 : blocked / queries;
}
