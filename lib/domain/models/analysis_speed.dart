/// Preset depth and movetime budgets for on-device Stockfish analysis.
enum AnalysisSpeed {
  fast(
    label: 'Fast',
    subtitle: 'Depth 12 · 100ms',
    depth: 12,
    movetimeMs: 100,
  ),
  balanced(
    label: 'Balanced',
    subtitle: 'Depth 15 · 250ms',
    depth: 15,
    movetimeMs: 250,
  ),
  deep(
    label: 'Deep',
    subtitle: 'Depth 18 · 500ms',
    depth: 18,
    movetimeMs: 500,
  );

  const AnalysisSpeed({
    required this.label,
    required this.subtitle,
    required this.depth,
    required this.movetimeMs,
  });

  final String label;
  final String subtitle;
  final int depth;
  final int movetimeMs;
}
