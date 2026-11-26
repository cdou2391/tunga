import 'package:flutter/services.dart';

/// One number picked from the phone's contacts.
class PickedContact {
  const PickedContact({required this.name, required this.number});

  /// Null when the contact has no name.
  final String? name;

  /// As the contact has it, such as `+250 788 123 456`.
  final String number;
}

/// Picks one number from the phone's contacts.
abstract interface class ContactPicker {
  /// Null means the person cancelled.
  Future<PickedContact?> pick();
}

/// The system contact picker. It hands back only the contact chosen, so tunga
/// needs no contacts permission and keeps nothing from it.
class AndroidContactPicker implements ContactPicker {
  const AndroidContactPicker();

  static const _channel = MethodChannel('tech.corecrest.tunga/contacts');

  @override
  Future<PickedContact?> pick() async {
    final picked = await _channel.invokeMapMethod<String, String?>('pick');
    final number = picked?['number'];
    if (number == null) return null;
    final name = picked?['name']?.trim();
    return PickedContact(
      name: name == null || name.isEmpty ? null : name,
      number: number,
    );
  }
}
