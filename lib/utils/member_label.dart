/// Appends the ` (you)` suffix when [isLocal] is true. Used wherever a member
/// name is rendered with a self-indicator (voice tiles, member sidebar).
String formatMemberLabel(String name, {required bool isLocal}) =>
    isLocal ? '$name (you)' : name;
