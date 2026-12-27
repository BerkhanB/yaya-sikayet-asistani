/// Result returned by `PortalSubmissionScreen` so the complaint screen can
/// preserve the draft and incident ID when some selected portals remain unsaved.
class PortalSubmissionResult {
  final String incidentId;
  final List<String> completedPortalIds;
  final List<String> remainingPortalIds;

  const PortalSubmissionResult({
    required this.incidentId,
    required this.completedPortalIds,
    required this.remainingPortalIds,
  });

  bool get allCompleted =>
      completedPortalIds.isNotEmpty && remainingPortalIds.isEmpty;

  bool get hasRemaining => remainingPortalIds.isNotEmpty;
}
