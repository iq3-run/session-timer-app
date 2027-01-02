/// What is in the store. Only [StoreReady] can be written to.
sealed class StoreSnapshot {
  const StoreSnapshot();
}

final class StoreReady extends StoreSnapshot {
  const StoreReady(this.document);

  /// `schema`, `storeId`, `revision`, `nextSeq`, `clock`, `state`, `inbox`.
  final Map<String, Object?> document;
}

/// The file cannot be read. It is kept until the user asks to start over.
final class StoreCorrupt extends StoreSnapshot {
  const StoreCorrupt(this.reason);

  final String reason;
}

/// Written by a newer version of the app, which the user should update to.
final class StoreNewerSchema extends StoreSnapshot {
  const StoreNewerSchema(this.schema);

  final int schema;
}

/// An operation to record: [action] on the [target] instance of [kind].
final class TimingOperation {
  const TimingOperation({
    required this.kind,
    required this.target,
    required this.action,
    this.args = const {},
  });

  final String kind;
  final String target;
  final String action;
  final Map<String, Object?> args;
}

abstract interface class TimingStore {
  Future<StoreSnapshot> snapshot();

  /// Returns the sequence number, or null when too many are pending.
  Future<int?> append(TimingOperation operation);

  /// Replaces the state and drops [processed] operations, unless something was
  /// written since [storeId] and [revision] were read.
  Future<bool> commit({
    required String storeId,
    required int revision,
    required Map<String, Object?> state,
    required List<int> processed,
  });

  /// Remembers "now" as the point a later reboot measures from.
  Future<void> checkpoint();

  Future<void> reset();
}

/// Keeps what the last time sync found, out of the device's backup.
abstract interface class ClockReferenceStore {
  /// Changes at every boot; null where the device does not count them.
  Future<int?> bootCount();

  /// What [write] stored last, or null.
  Future<String?> read();

  Future<void> write(String text);
}
