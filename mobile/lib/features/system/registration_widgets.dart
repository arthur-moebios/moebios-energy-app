import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import 'registration_form.dart';
import 'system_style.dart';

/// The parts the three registration forms of "Equipamentos" are made of: the
/// full-height sheet with its summary and its Save button, a labelled field, a
/// block that folds ("Para o instalador") and the way a save is sent.

/// The sheet: a handle and a close button, a title and the name of the
/// inverter (never cut), a live summary under them, the form that scrolls, and
/// at the bottom what went wrong and the Save button.
///
/// It fits any room. On a short screen the title and the summary scroll with
/// the form; with the keyboard up the summary shrinks to one line; and where
/// there is almost no room at all (a phone on its side with the keyboard) the
/// Save button scrolls too: nothing is fixed that could leave the form with no
/// height. The keyboard lifts all of it, so it never covers a field.
///
/// Closing with something typed and not saved (back, the close button, a tap
/// outside, a pull down on the top) asks "Descartar alterações?" first.
class RegistrationFrame extends StatelessWidget {
  const RegistrationFrame({
    required this.title,
    required this.inverterName,
    required this.summary,
    required this.children,
    required this.saveLabel,
    required this.canSave,
    required this.saving,
    required this.dirty,
    required this.onSave,
    this.summaryNote,
    this.summaryHelp,
    this.failure,
    this.disabledReason,
    this.fullHeight = true,
    super.key,
  });

  final String title;
  final String inverterName;

  /// "8 placas · 4,4 kW de placas", worked out from the fields as they change.
  final String summary;
  final String? summaryNote;

  /// A line that explains the summary; it makes room while the keyboard is up.
  final String? summaryHelp;
  final List<Widget> children;
  final String saveLabel;
  final bool canSave;
  final bool saving;

  /// Something was typed that is not saved (and not what the sheet opened
  /// with): closing asks first.
  final bool dirty;
  final VoidCallback onSave;
  final SaveFailure? failure;

  /// Why Save is off, when the person should be told.
  final String? disabledReason;

  /// The sheet takes the whole height; with false it takes what it needs.
  final bool fullHeight;

  /// On a screen shorter than this (in logical pixels, no keyboard) the title
  /// and the summary scroll with the form.
  static const _roomToFixHeader = 700.0;

  /// Below this much room nothing is fixed: not even the Save button.
  static const _roomToFixButton = 320.0;

  Future<void> _confirmDiscard(BuildContext context) async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Descartar alterações?'),
        content: const Text('O que você digitou ainda não foi salvo.'),
        actions: [
          TextButton(
            key: const ValueKey('discard-keep'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Continuar editando'),
          ),
          FilledButton(
            key: const ValueKey('discard-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Descartar'),
          ),
        ],
      ),
    );
    if (discard == true && context.mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SystemColors.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    final typing = insets > 0;
    final failure = this.failure;

    final top = _SheetTop(
      key: const ValueKey('registration-top'),
      onClose: () => Navigator.of(context).maybePop(),
    );
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: theme.textTheme.titleLarge),
        ),
        const SizedBox(height: 3),
        Text(
          inverterName,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: muted,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
    final lines = typing ? const <String>[] : [?summaryNote, ?summaryHelp];
    final summaryBox = Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        key: const ValueKey('registration-summary'),
        padding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: typing ? 7 : 10,
        ),
        decoration: BoxDecoration(
          color: colors.inverterSoft,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.summarize_outlined, size: 20, color: colors.inverter),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    summary,
                    style: TextStyle(
                      fontSize: typing ? 14 : 15,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  for (final line in lines)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        line,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: muted,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    final footerItems = <Widget>[
      if (failure != null) ...[
        RegistrationBanner(failure: failure, onRetry: onSave),
        const SizedBox(height: 10),
      ],
      if (disabledReason != null && !saving && !typing)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            disabledReason!,
            key: const ValueKey('registration-reason'),
            style: TextStyle(fontSize: 12.5, height: 1.4, color: muted),
          ),
        ),
      FilledButton.icon(
        key: const ValueKey('registration-save'),
        onPressed: canSave && !saving ? onSave : null,
        icon: saving
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.check_rounded),
        label: Text(saving ? 'Salvando…' : saveLabel),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
      ),
    ];

    return PopScope(
      canPop: !dirty && !saving,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !saving) {
          _confirmDiscard(context);
        }
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: insets),
        child: LayoutBuilder(
          builder: (context, box) {
            final room = box.hasBoundedHeight ? box.maxHeight : 100000.0;
            final everythingScrolls = room < _roomToFixButton;
            // Decided by the height of the screen with no keyboard, so that
            // raising the keyboard does not move the title into the form (a
            // field would be carried away from under the cursor).
            final headerScrolls =
                everythingScrolls || room + insets < _roomToFixHeader;
            final list = ListView(
              shrinkWrap: !fullHeight,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
              children: [
                if (everythingScrolls) top,
                if (headerScrolls) ...[
                  header,
                  const SizedBox(height: 10),
                  summaryBox,
                  const SizedBox(height: 12),
                ],
                ...children,
                if (everythingScrolls) ...[
                  const SizedBox(height: 4),
                  ...footerItems,
                ],
              ],
            );
            final column = Column(
              mainAxisSize: fullHeight ? MainAxisSize.max : MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!everythingScrolls) top,
                if (!headerScrolls) ...[
                  Padding(
                    key: const ValueKey('registration-head'),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: header,
                  ),
                  Padding(
                    key: const ValueKey('registration-head-summary'),
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
                    child: summaryBox,
                  ),
                ],
                // Keyed, so the form keeps its place (and the cursor in a field)
                // when the title and the summary move in or out of it.
                if (fullHeight)
                  Expanded(
                    key: const ValueKey('registration-form'),
                    child: list,
                  )
                else
                  Flexible(
                    key: const ValueKey('registration-form'),
                    child: list,
                  ),
                if (!everythingScrolls)
                  DecoratedBox(
                    key: const ValueKey('registration-footer'),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(color: theme.dividerColor),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                      child: SafeArea(
                        top: false,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: footerItems,
                        ),
                      ),
                    ),
                  ),
              ],
            );
            return fullHeight
                ? SizedBox(height: double.infinity, child: column)
                : column;
          },
        ),
      ),
    );
  }
}

/// The top of a sheet: a handle and "Fechar". Pulling it down closes the
/// sheet too, through the same question as the close button when something
/// was typed (the sheet itself is not dragged, so it never closes by a
/// stray swipe over the form).
class _SheetTop extends StatelessWidget {
  const _SheetTop({required this.onClose, super.key});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onVerticalDragEnd: (details) {
      if ((details.primaryVelocity ?? 0) > 300) {
        onClose();
      }
    },
    child: SizedBox(
      height: 48,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ExcludeSemantics(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.onSurfaceVariant
                    .withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          Positioned(
            right: 8,
            child: IconButton(
              key: const ValueKey('registration-close'),
              tooltip: 'Fechar',
              onPressed: onClose,
              icon: const Icon(Icons.close_rounded),
            ),
          ),
        ],
      ),
    ),
  );
}

/// What went wrong, above the Save button, with "Tentar de novo" when the
/// same request can simply be sent again.
class RegistrationBanner extends StatelessWidget {
  const RegistrationBanner({
    required this.failure,
    required this.onRetry,
    super.key,
  });

  final SaveFailure failure;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = SystemColors.of(context);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        key: const ValueKey('registration-banner'),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: colors.badSoft,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.badBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: colors.bad,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    failure.message,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                      color: colors.bad,
                    ),
                  ),
                ),
              ],
            ),
            if (failure.canRetry)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('registration-retry'),
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Tentar de novo'),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.bad,
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A field with its label above (so it is never cut), a short help line and
/// the sentence about it under the box.
class RegField extends StatelessWidget {
  const RegField({
    required this.controller,
    required this.label,
    this.help,
    this.hint,
    this.unit,
    this.error,
    this.note,
    this.numeric = true,
    this.enabled = true,
    this.locked = false,
    this.onChanged,
    this.onBlur,
    this.last = false,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String? help;

  /// An example, grey, inside the box while it is empty.
  final String? hint;
  final String? unit;
  final String? error;

  /// A line under the box that is not an error ("Vem do modelo escolhido.").
  final String? note;
  final bool numeric;
  final bool enabled;

  /// A value that comes from somewhere else (the model chosen in the list):
  /// shown in full contrast on a grey box, and not edited.
  final bool locked;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onBlur;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 14.5,
              height: 1.3,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (help != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                help!,
                style: TextStyle(fontSize: 12.5, height: 1.4, color: muted),
              ),
            ),
          const SizedBox(height: 7),
          Focus(
            onFocusChange: (has) {
              if (!has) {
                onBlur?.call();
              }
            },
            child: TextField(
              controller: controller,
              enabled: enabled,
              readOnly: locked,
              canRequestFocus: !locked,
              showCursor: !locked,
              enableInteractiveSelection: !locked,
              onChanged: onChanged,
              keyboardType: numeric
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : TextInputType.text,
              textInputAction: last
                  ? TextInputAction.done
                  : TextInputAction.next,
              textCapitalization: numeric
                  ? TextCapitalization.none
                  : TextCapitalization.sentences,
              inputFormatters: numeric
                  ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\s]'))]
                  : null,
              decoration: InputDecoration(
                hintText: hint,
                suffixText: unit,
                errorText: error,
                errorMaxLines: 3,
                fillColor: locked
                    ? theme.colorScheme.surfaceContainerHighest.withValues(
                        alpha: 0.7,
                      )
                    : null,
                suffixIcon: locked
                    ? Icon(Icons.lock_outline_rounded, size: 18, color: muted)
                    : null,
              ),
            ),
          ),
          if (note != null && error == null)
            Padding(
              padding: const EdgeInsets.only(top: 5, left: 4),
              child: Text(
                note!,
                style: TextStyle(fontSize: 12.5, height: 1.4, color: muted),
              ),
            ),
        ],
      ),
    );
  }
}

/// A heading inside a form ("Modelo da bateria").
class RegHeading extends StatelessWidget {
  const RegHeading(this.text, {this.help, super.key});

  final String text;
  final String? help;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(text, style: theme.textTheme.titleMedium),
          ),
          if (help != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                help!,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A block that folds, shut at first: the technical part of a form.
class RegCollapsible extends StatelessWidget {
  const RegCollapsible({
    required this.title,
    required this.subtitle,
    required this.open,
    required this.onToggle,
    required this.children,
    this.attention,
    super.key,
  });

  final String title;
  final String subtitle;

  /// Said instead of [subtitle], in the color of an error, while something in
  /// the block needs the person's eyes.
  final String? attention;
  final bool open;
  final VoidCallback onToggle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: open,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: onToggle,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              attention ?? subtitle,
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.4,
                                fontWeight: attention == null
                                    ? null
                                    : FontWeight.w600,
                                color: attention == null
                                    ? muted
                                    : theme.colorScheme.error,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        open
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        color: muted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (open)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
        ],
      ),
    );
  }
}

/// What a sheet answers to the screen that opened it when it was saved: the
/// sentence of confirmation, and what is still to be seen about the wiring of
/// the batteries (the screen then asks for an "Entendi" instead of a quiet
/// line).
class RegistrationSaved {
  const RegistrationSaved(this.done, [this.wiring]);

  final String done;
  final WiringNotice? wiring;
}

/// What a sheet does to send its save: the request, the reload of the
/// dashboard and closing the sheet with a [RegistrationSaved]. A failure stays
/// in the sheet with what was typed.
mixin RegistrationSaving<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool saving = false;
  SaveFailure? failure;

  int get plantId;

  /// Marks the fields the server refused; returns the failure to show (a 422
  /// that marked nothing becomes a plain sentence).
  SaveFailure markRefused(SaveFailure failure);

  Future<void> submitRegistration({
    required Future<JsonMap> Function(ApiClient api) send,
    required String done,
    WiringNotice? Function(JsonMap response)? notice,
    String? messageOnlyKey,
  }) async {
    if (saving) {
      return;
    }
    setState(() {
      saving = true;
      failure = null;
    });
    final api = ref.read(apiClientProvider);
    final container = ProviderScope.containerOf(context);
    final navigator = Navigator.of(context);
    final plant = plantId;
    try {
      final response = await send(api);
      container.invalidate(dashboardProvider(plant));
      final wiring = notice?.call(response);
      if (mounted) {
        navigator.pop(RegistrationSaved(done, wiring));
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      final found = saveFailure(error, messageOnlyKey: messageOnlyKey);
      setState(() {
        saving = false;
        failure = found.kind == FailureKind.invalid
            ? markRefused(found)
            : found;
      });
    }
  }
}
