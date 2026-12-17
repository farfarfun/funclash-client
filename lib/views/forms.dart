import 'package:flutter/material.dart';

import '../common/shape.dart';
import '../l10n/generated/strings.dart';
import '../remote/endpoint.dart';

enum Entry { link, profile, dav, pair }

Future<bool> confirm(
  BuildContext context,
  String title,
  Iterable<String> devices, {
  String? warning,
}) async {
  final text = Strings.of(context)!;
  return await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: AppShape.surface,
          title: Text(title),
          scrollable: true,
          content: Text([?warning, ...devices].join('\n\n')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(text.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(text.confirm),
            ),
          ],
        ),
      ) ??
      false;
}

Future<List<String>?> input(BuildContext context, Entry type) async {
  final l = Strings.of(context)!;
  final fields = switch (type) {
    Entry.link => [l.link],
    Entry.profile => [l.subscription, l.name],
    Entry.dav => [l.directory, l.username, l.password, l.passphrase],
    Entry.pair => [l.deviceName],
  };
  final form = GlobalKey<FormState>();
  final values = List.filled(fields.length, '');
  return showDialog<List<String>>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      shape: AppShape.surface,
      title: Text(switch (type) {
        Entry.link => l.add,
        Entry.profile => l.addProfile,
        Entry.dav => l.setup,
        Entry.pair => l.pair,
      }),
      content: SizedBox(
        width: 420,
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, label) in fields.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: TextFormField(
                    autofocus: i == 0,
                    autocorrect: false,
                    enableSuggestions: false,
                    obscureText:
                        i >= 2 ||
                        (i == 0 &&
                            (type == Entry.link || type == Entry.profile)),
                    textInputAction: i + 1 == fields.length
                        ? TextInputAction.done
                        : TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: label,
                      hintText: i == 0 && type != Entry.pair
                          ? 'https://…'
                          : null,
                    ),
                    onSaved: (value) =>
                        values[i] = i >= 2 ? value! : value!.trim(),
                    validator: (value) {
                      final raw = value?.trim() ?? '';
                      if (type == Entry.pair)
                        return raw.isEmpty || raw.length > 64
                            ? l.invalid
                            : null;
                      if (i == 3 &&
                          (raw.runes.length < 12 || value == values[2]))
                        return l.passphrase;
                      if (i > 0) {
                        if (type == Entry.profile) return null;
                        return raw.isEmpty || (i == 1 && raw.contains(':'))
                            ? l.invalid
                            : null;
                      }
                      if (type == Entry.link)
                        return Endpoint.parse(raw) == null
                            ? l.invalidLink
                            : null;
                      final uri = Uri.tryParse(raw);
                      if (uri == null ||
                          uri.host.isEmpty ||
                          uri.userInfo.isNotEmpty ||
                          uri.hasFragment)
                        return l.invalid;
                      if (type == Entry.dav)
                        return secureAddress(uri) ? null : l.secure;
                      return const {'http', 'https'}.contains(uri.scheme)
                          ? null
                          : l.invalid;
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.cancel)),
        FilledButton(
          onPressed: () {
            form.currentState!.save();
            if (!form.currentState!.validate()) return;
            Navigator.pop(ctx, values);
          },
          child: Text(l.confirm),
        ),
      ],
    ),
  );
}
