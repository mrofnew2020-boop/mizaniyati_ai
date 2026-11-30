class CapStatus {
  final bool exceeded;
  final double cap;
  final double currentTotal;
  final double ratio;

  const CapStatus({
    required this.exceeded,
    required this.cap,
    required this.currentTotal,
    required this.ratio,
  });
}
