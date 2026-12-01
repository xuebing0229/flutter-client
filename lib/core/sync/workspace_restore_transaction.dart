Future<void> runWorkspaceRestoreTransaction({
  required Future<void> Function() applyWorkspace,
  required Future<void> Function() commitSyncHistory,
  required Future<void> Function() rollbackWorkspace,
}) async {
  try {
    await applyWorkspace();
    await commitSyncHistory();
  } catch (error, stackTrace) {
    await rollbackWorkspace();
    Error.throwWithStackTrace(error, stackTrace);
  }
}
