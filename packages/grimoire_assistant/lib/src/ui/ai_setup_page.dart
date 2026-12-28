import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_llm/realm_llm.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/assistant_cubit.dart';
import '../repositories/ai_choice.dart';
import 'assistant_controls.dart';

/// Where the person chooses who answers, and gives their key.
///
/// Needs an [AssistantCubit] above it.
class AiSetupPage extends StatefulWidget {
  /// Creates the page. It starts with [current], if there is one.
  const AiSetupPage({
    super.key,
    this.current,
    this.pageOrigin,
    this.isDemo = false,
  });

  /// What the person has chosen until now.
  final AiChoice? current;

  /// The address of this page, which a program on this device has to allow.
  final String? pageOrigin;

  /// Whether nothing stays, because nobody has signed in.
  final bool isDemo;

  @override
  State<AiSetupPage> createState() => _AiSetupPageState();
}

class _AiSetupPageState extends State<AiSetupPage> {
  /// Where Ollama answers, unless somebody has changed that.
  static final _usualAddress = Uri(
    scheme: 'http',
    host: 'localhost',
    port: 11434,
    path: 'v1',
  );

  late AiProvider _provider = _saved?.provider ?? .thisDevice;
  late final _address = TextEditingController(text: _addressFor(_provider));
  final _key = TextEditingController();
  late final _model = TextEditingController(text: widget.current?.model);
  late bool _isOwn = _saved?.isOwn ?? false;

  String? _addressError;
  String? _keyError;

  /// Why there are no models.
  String? _problem;

  /// Who offers [_models]. `null` until the service has said something.
  AiAccess? _access;

  /// What can be chosen. Empty if the person has to type it.
  List<String> _models = const [];
  bool _isLooking = false;

  /// Goes up with each change, so that a late answer is not for another form.
  int _changes = 0;

  AiAccess? get _saved => widget.current?.access;

  @override
  void dispose() {
    _address.dispose();
    _key.dispose();
    _model.dispose();
    super.dispose();
  }

  String _addressFor(AiProvider provider) => switch (_saved) {
    AiAccess(provider: final saved, :final server?) when saved == provider =>
      server.toString(),
    _ => provider == .thisDevice ? _usualAddress.toString() : '',
  };

  /// What was found is not for the form as it is now.
  void _changed([VoidCallback? change]) => setState(() {
    change?.call();
    _changes++;
    _access = null;
    _models = const [];
    _isLooking = false;
    _addressError = _keyError = _problem = null;
  });

  void _choose(AiProvider? provider) {
    if (provider != null && provider != _provider) {
      _changed(() {
        _provider = provider;
        _address.text = _addressFor(provider);
        _key.clear(); // It is for one service only.
      });
    }
  }

  bool get _needsAddress => _provider == .thisDevice || _provider == .other;

  /// Whether the saved key is for what the form says, so that nobody has to type
  /// it again.
  bool _hasKeyFor(Uri? server) =>
      _saved?.key != null &&
      _saved!.isSamePlaceAs(AiAccess(provider: _provider, server: server));

  Uri? get _server =>
      _needsAddress ? parseLlmServer(_address.text, isTyped: true) : null;

  /// Reads the form, or says what is wrong with it.
  AiAccess? _read() {
    final server = _server;
    final addressError = switch (server) {
      null when _needsAddress =>
        'Type an address such as ai.example.com/v1. It has to be one with '
            'https, unless it is on this device.',
      final server? when _provider == .thisDevice && !isThisDevice(server) =>
        'This is another device. Choose "Another service" for it.',
      _ => null,
    };
    final typed = _key.text.trim();
    final key = typed.isNotEmpty
        ? typed
        : _hasKeyFor(server)
        ? _saved!.key
        : null;
    final keyError = switch (key) {
      null when !_needsAddress => 'Paste your key.',
      final key? when !isLlmSecret(key) =>
        'This is not a key. It has no spaces or special letters.',
      _ => null,
    };
    if (addressError != null || keyError != null) {
      setState(() {
        _addressError = addressError;
        _keyError = keyError;
      });
      return null;
    }
    return AiAccess(
      provider: _provider,
      server: server,
      key: key,
      isOwn: _provider == .other && _isOwn,
    );
  }

  Future<void> _look() async {
    _changed();
    final access = _read();
    if (access == null) {
      return;
    }
    final change = _changes;
    setState(() => _isLooking = true);
    final result = await context.read<AssistantCubit>().models(access);
    if (!mounted || change != _changes) {
      return;
    }
    setState(() {
      _isLooking = false;
      switch (result) {
        case Ok(value: []):
          _problem = access.provider == .thisDevice
              ? 'The program answers, but it has no model yet. Download one '
                    'there first.'
              : '${atStart(access.name)} offers no model for this key.';
        case Ok(value: final models):
          _access = access;
          _models = models;
          if (!models.contains(_model.text)) {
            _model.text = models.length == 1 ? models.single : '';
          }
        case Err(error: .request):
          // Not every service has a list.
          _access = access;
        case Err(:final error):
          _problem = explainProblem(
            error,
            access,
            pageOrigin: widget.pageOrigin,
          );
      }
    });
  }

  void _save(AiChoice choice) {
    unawaited(context.read<AssistantCubit>().choose(choice));
    Navigator.pop(context);
  }

  void _remove() {
    context.read<AssistantCubit>().forget();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => RealmPage(
    topBar: const RealmTopBar(
      title: Text('Who answers?'),
      backKey: ValueKey('grimoire_ai_setup_back'),
    ),
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: 16,
            children: [
              _providers(),
              if (_needsAddress) _addressField(),
              if (_provider == .other) _ownSwitch(),
              _keyField(),
              Text(
                widget.isDemo
                    ? 'Your key goes only to the service itself. This is a '
                          'demo, so it is forgotten when you close this page.'
                    : 'Your key stays on this device, locked with your '
                          'passphrase, and goes only to the service itself. '
                          'Signing out deletes it.',
                style: context.texts.small,
              ),
              if (_access case final access?)
                ..._modelChoice(access)
              else
                _lookButton(),
              if (_problem case final problem?)
                ProblemText(
                  problem,
                  key: const ValueKey('grimoire_ai_setup_problem'),
                ),
              if (widget.current != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: assistantControl(
                    'remove',
                    (key) => RealmButton.quiet(
                      key: key,
                      icon: const Icon(RealmIcons.delete),
                      onPressed: _remove,
                      child: const Text('Remove the model and its key'),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _providers() => RadioGroup<AiProvider>(
    groupValue: _provider,
    onChanged: _choose,
    child: RealmCard(
      child: Column(
        children: [
          for (final (provider, title, subtitle) in const [
            (
              AiProvider.thisDevice,
              'A model on this device',
              'Such as with Ollama or LM Studio. Mostly without a key.',
            ),
            (AiProvider.anthropic, 'Anthropic', 'Claude, with your own key.'),
            (AiProvider.openAi, 'OpenAI', 'GPT, with your own key.'),
            (
              AiProvider.other,
              'Another service',
              "Any with OpenAI's Chat Completions API.",
            ),
          ])
            assistantControl(
              'provider_${provider.name}',
              (key) => RealmRadioTile(
                key: key,
                value: provider,
                title: Text(title),
                subtitle: Text(subtitle),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _addressField() => assistantControl(
    'address',
    (key) => RealmTextField(
      key: key,
      controller: _address,
      label: 'Address',
      helper: _provider == .thisDevice
          ? 'Ollama has this one, unless you changed it.'
          : null,
      error: _addressError,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: .url,
      onChanged: (_) => _changed(),
    ),
  );

  Widget _ownSwitch() => assistantControl(
    'own_service',
    (key) => RealmSwitchTile(
      key: key,
      padding: .zero,
      title: const Text('Only I run this service'),
      subtitle: const Text(
        'Then it may read all your notes, also those that no cloud AI may.',
      ),
      value: _isOwn,
      onChanged: (isOwn) => _changed(() => _isOwn = isOwn),
    ),
  );

  Widget _keyField() => assistantControl(
    'key',
    (key) => RealmTextField(
      key: key,
      controller: _key,
      label: _needsAddress ? 'Key, if it wants one' : 'Your key',
      helper: _hasKeyFor(_server)
          ? 'You have saved one. Leave this empty to keep it.'
          : null,
      error: _keyError,
      obscureText: true,
      autocorrect: false,
      enableSuggestions: false,
      onChanged: (_) => _changed(),
      onSubmitted: (_) => unawaited(_look()),
    ),
  );

  Widget _lookButton() => assistantControl(
    'find_models',
    (key) => RealmButton(
      key: key,
      onPressed: _isLooking ? null : () => unawaited(_look()),
      icon: _isLooking ? const RealmSpinner(size: 18) : null,
      child: Text(_isLooking ? 'Looking for models…' : 'Find models'),
    ),
  );

  List<Widget> _modelChoice(AiAccess access) {
    final model = _model.text.trim();
    final choice = model.isEmpty ? null : AiChoice(access, model);
    return [
      assistantControl(
        'model',
        (key) => _models.isEmpty
            ? RealmTextField(
                key: key,
                controller: _model,
                label: 'Model',
                helper: 'The service has no list, so type its name.',
                autocorrect: false,
                enableSuggestions: false,
                onChanged: (_) => setState(() {}),
              )
            : RealmSelect<String>(
                key: key,
                label: 'Model',
                hint: 'Choose one',
                value: _models.contains(model) ? model : null,
                options: [
                  for (final (index, model) in _models.indexed)
                    RealmOption(
                      value: model,
                      key: ValueKey('grimoire_ai_model_$index'),
                      identifier: 'grimoire_ai_model_$index',
                      child: Text(model),
                    ),
                ],
                onChanged: (model) => setState(() => _model.text = model),
              ),
      ),
      if (choice != null)
        Semantics(
          liveRegion: true,
          child: Text(
            choice.trustTier == .strictLocal
                ? '${atStart(choice.reader)} may read all your notes.'
                      '${access.provider == .thisDevice ? ' Nothing leaves '
                                'this device.' : ''}'
                : 'Your questions, and parts of notes that fit, go to '
                      '${choice.reader}. You choose which notes it may read.',
            key: const ValueKey('grimoire_ai_setup_reach'),
          ),
        ),
      assistantControl(
        'save',
        (key) => RealmButton(
          key: key,
          onPressed: choice == null ? null : () => _save(choice),
          child: const Text('Use this model'),
        ),
      ),
    ];
  }
}
