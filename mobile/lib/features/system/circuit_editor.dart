import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';
import '../../shared/formatters.dart';
import 'system_format.dart';

Future<void> openQdlEditor(
  BuildContext context, {
  required int plantId,
  required Map<String, dynamic> board,
  required Map<String, dynamic> inverter,
  required Map<String, dynamic> topology,
  required Map<String, dynamic> layout,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (context) => QdlCircuitEditor(
    plantId: plantId,
    board: board,
    inverter: inverter,
    topology: topology,
    layout: layout,
  ),
);

class QdlCircuitEditor extends ConsumerStatefulWidget {
  const QdlCircuitEditor({
    super.key,
    required this.plantId,
    required this.board,
    required this.inverter,
    required this.topology,
    required this.layout,
  });

  final int plantId;
  final Map<String, dynamic> board;
  final Map<String, dynamic> inverter;
  final Map<String, dynamic> topology;
  final Map<String, dynamic> layout;

  @override
  ConsumerState<QdlCircuitEditor> createState() => _QdlCircuitEditorState();
}

class _QdlCircuitEditorState extends ConsumerState<QdlCircuitEditor> {
  late Map<String, dynamic> _topology;
  bool _dirty = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _topology = asJsonMap(jsonDecode(jsonEncode(widget.topology)));
  }

  List<Map<String, dynamic>> get _nodes => asJsonMaps(_topology['nodes']);

  List<Map<String, dynamic>> get _connections =>
      asJsonMaps(_topology['connections']);

  List<Map<String, dynamic>> get _circuits {
    final boardId = widget.board['id']?.toString();
    if (boardId == null) {
      return const [];
    }
    final connectedIds = _connections
        .where(
          (connection) =>
              connection['from']?.toString() == boardId ||
              connection['to']?.toString() == boardId,
        )
        .map(
          (connection) => connection['from']?.toString() == boardId
              ? connection['to']?.toString()
              : connection['from']?.toString(),
        )
        .whereType<String>()
        .toSet();

    return _nodes
        .where(
          (node) =>
              node['type'] == 'circuit' &&
              connectedIds.contains(node['id']?.toString()),
        )
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final outputVoltage = parseNumber(widget.inverter['ac_output_voltage']);
    final title = widget.board['label']?.toString() ?? 'Quadro de distribuição';
    final modelName =
        widget.inverter['nickname']?.toString().trim().isNotEmpty == true
        ? widget.inverter['nickname'].toString()
        : widget.inverter['name']?.toString() ?? 'Inversor';

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      minChildSize: 0.58,
      maxChildSize: 0.96,
      builder: (context, scrollController) => Column(
        children: [
          Expanded(
            child: ListView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              children: [
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 5),
                Text(
                  'Circuitos alimentados pela saída do inversor $modelName.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    StatusBadge(
                      label: outputVoltage == null
                          ? 'Tensão sem leitura atual'
                          : '${formatValue(outputVoltage, decimals: 1)} V medidos',
                      color: outputVoltage == null
                          ? AppTheme.orange
                          : AppTheme.green,
                    ),
                    StatusBadge(
                      label: _circuits.length == 1
                          ? '1 circuito'
                          : '${_circuits.length} circuitos',
                      color: AppTheme.purple,
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                SectionHeading(
                  'Circuitos cadastrados',
                  trailing: TextButton.icon(
                    onPressed: _saving ? null : () => _editCircuit(),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Adicionar'),
                  ),
                ),
                if (_circuits.isEmpty)
                  const EmptyPanel(
                    title: 'Nenhum circuito cadastrado',
                    message: 'Adicione os circuitos deste quadro. Potência e corrente serão estimativas informadas por você.',
                    icon: Icons.electrical_services_outlined,
                  )
                else
                  ..._circuits.map(_circuitTile),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.orange.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Text(
                    'A tensão vem da leitura do inversor. O consumo total do inversor não permite medir cada circuito separadamente; os valores cadastrados são estimativas.',
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: FilledButton.icon(
                onPressed: !_dirty || _saving ? null : _save,
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: Text(_saving ? 'Salvando…' : 'Salvar alterações'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _circuitTile(Map<String, dynamic> circuit) {
    final properties = asJsonMap(circuit['properties']);
    final number = properties['circuit_number']?.toString() ?? 'Circuito';
    final power = parseNumber(properties['installed_power_w']);
    final current = parseNumber(properties['average_current_a']);
    final breaker = parseNumber(properties['breaker_rating_a']);
    final interruptCapacity = parseNumber(
      properties['breaker_interrupting_capacity_ka'],
    );

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$number · ${circuit['label'] ?? 'Circuito'}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Editar circuito',
                  onPressed: _saving ? null : () => _editCircuit(circuit),
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: 'Remover circuito',
                  onPressed: _saving ? null : () => _removeCircuit(circuit),
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                StatusBadge(
                  label: power == null
                      ? 'Potência não informada'
                      : formatPower(power),
                  color: AppTheme.orange,
                ),
                if (current != null)
                  StatusBadge(
                    label: '${formatValue(current, decimals: 1)} A estimados',
                    color: AppTheme.purple,
                  ),
                if (breaker != null)
                  StatusBadge(
                    label: 'Disjuntor ${formatValue(breaker, decimals: 0)} A',
                    color: AppTheme.green,
                  ),
                if (interruptCapacity != null)
                  StatusBadge(
                    label:
                        'Interrupção ${formatValue(interruptCapacity * 1000, decimals: 0)} A',
                    color: const Color(0xFF536C78),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'A tensão é compartilhada da leitura do inversor; não há medição individual deste circuito.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editCircuit([Map<String, dynamic>? circuit]) async {
    final properties = asJsonMap(circuit?['properties']);
    final initialNumber = circuit == null
        ? _nextCircuitNumber()
        : properties['circuit_number']?.toString() ?? '';
    final result = await showModalBottomSheet<Map<String, Object?>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => CircuitFormSheet(
        circuit: circuit,
        properties: properties,
        initialNumber: initialNumber,
        outputVoltage: parseNumber(widget.inverter['ac_output_voltage']),
      ),
    );
    if (result == null || !mounted) {
      return;
    }

    final number = result['circuit_number']?.toString().trim() ?? '';
    final duplicate = _circuits.any((item) {
      if (item['id'] == circuit?['id']) {
        return false;
      }
      return asJsonMap(
            item['properties'],
          )['circuit_number']?.toString().trim().toUpperCase() ==
          number.toUpperCase();
    });
    if (duplicate) {
      setState(() => _error = 'Esse número já está sendo usado neste quadro.');
      return;
    }

    final currentNodes = _nodes;
    final currentConnections = _connections;
    final boardId = widget.board['id']?.toString();
    if (boardId == null) {
      return;
    }
    final circuitId =
        circuit?['id']?.toString() ??
        'mobile-circuit-${DateTime.now().microsecondsSinceEpoch}';
    final outputVoltage = parseNumber(widget.inverter['ac_output_voltage']);
    final timestamp = parseNumber(widget.inverter['timestamp']);
    final boardProperties = asJsonMap(widget.board['properties']);
    final interruptingCapacityA = parseNumber(
      result['breaker_interrupting_capacity_a'],
    );
    final nextProperties = <String, dynamic>{
      ...properties,
      'inverter_id': int.tryParse('${widget.inverter['id']}'),
      'circuit_number': number,
      'phase_count': boardProperties['phase_count'],
      'installed_power_w': result['installed_power_w'],
      'average_current_a': result['average_current_a'],
      'breaker_rating_a': result['breaker_rating_a'],
      'breaker_interrupting_capacity_ka':
          interruptingCapacityA != null && interruptingCapacityA > 0
          ? interruptingCapacityA / 1000
          : null,
    };
    if (outputVoltage != null && outputVoltage > 0) {
      nextProperties['voltage_v'] = outputVoltage;
      nextProperties['voltage_source'] = 'inverter_telemetry';
      if (timestamp != null && timestamp >= 0) {
        nextProperties['voltage_captured_at_epoch'] = timestamp.round();
      }
    } else {
      nextProperties.remove('voltage_v');
      nextProperties.remove('voltage_source');
      nextProperties.remove('voltage_captured_at_epoch');
    }
    nextProperties.removeWhere((key, value) => value == null);
    final nextCircuit = <String, dynamic>{
      'id': circuitId,
      'type': 'circuit',
      'label': result['label'],
      'catalog_id': circuit?['catalog_id'],
      'properties': nextProperties,
    };
    final nodes =
        currentNodes
            .where((item) => item['id'] != circuitId)
            .toList(growable: true)
          ..add(nextCircuit);
    final connections = currentConnections
        .where((item) => item['from'] != circuitId && item['to'] != circuitId)
        .toList(growable: true);
    connections.add({
      'id': 'mobile-qdl-link-${DateTime.now().microsecondsSinceEpoch}',
      'from': boardId,
      'to': circuitId,
      'connection_type': 'ac_phase',
      'from_port_type': 'ac_phase',
      'to_port_type': 'ac_phase',
      'cable': <String, Object?>{},
    });

    setState(() {
      _topology = {..._topology, 'nodes': nodes, 'connections': connections};
      _dirty = true;
      _error = null;
    });
  }

  void _removeCircuit(Map<String, dynamic> circuit) {
    final id = circuit['id']?.toString();
    if (id == null) {
      return;
    }
    setState(() {
      _topology = {
        ..._topology,
        'nodes': _nodes.where((node) => node['id'] != id).toList(),
        'connections': _connections
            .where(
              (connection) =>
                  connection['from'] != id && connection['to'] != id,
            )
            .toList(),
      };
      _dirty = true;
      _error = null;
    });
  }

  String _nextCircuitNumber() {
    final used = _circuits
        .map(
          (circuit) => asJsonMap(
            circuit['properties'],
          )['circuit_number']?.toString().toUpperCase(),
        )
        .whereType<String>()
        .toSet();
    var index = 1;
    while (used.contains('C${index.toString().padLeft(2, '0')}')) {
      index++;
    }
    return 'C${index.toString().padLeft(2, '0')}';
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(apiClientProvider)
          .saveElectricalDiagramDraft(widget.plantId, _topology, widget.layout);
      ref.invalidate(diagramProvider(widget.plantId));
      if (mounted) {
        Navigator.of(context).pop();
      }
    } on DioException catch (error) {
      final statusCode = error.response?.statusCode;
      final responseBody = error.response?.data;
      final serverMessage = responseBody is Map
          ? responseBody['message']?.toString()
          : null;
      setState(() {
        _error = statusCode == 403
            ? 'Entre novamente para autorizar a edição deste diagrama.'
            : serverMessage ??
                  'Não foi possível salvar os circuitos. Tente novamente.';
      });
    } catch (_) {
      setState(
        () => _error = 'Não foi possível salvar os circuitos. Tente novamente.',
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }
}

class CircuitFormSheet extends StatefulWidget {
  const CircuitFormSheet({
    super.key,
    required this.circuit,
    required this.properties,
    required this.initialNumber,
    required this.outputVoltage,
  });

  final Map<String, dynamic>? circuit;
  final Map<String, dynamic> properties;
  final String initialNumber;
  final double? outputVoltage;

  @override
  State<CircuitFormSheet> createState() => _CircuitFormSheetState();
}

class _CircuitFormSheetState extends State<CircuitFormSheet> {
  late final TextEditingController _number;
  late final TextEditingController _name;
  late final TextEditingController _power;
  late final TextEditingController _current;
  late final TextEditingController _breaker;
  late final TextEditingController _interrupt;

  @override
  void initState() {
    super.initState();
    _number = TextEditingController(text: widget.initialNumber);
    _name = TextEditingController(text: widget.circuit?['label']?.toString());
    _power = _controller('installed_power_w');
    _current = _controller('average_current_a');
    _breaker = _controller('breaker_rating_a');
    final interruptKa = parseNumber(
      widget.properties['breaker_interrupting_capacity_ka'],
    );
    // In whole amperes, with no thousands mark: "3000", never "3.000", which
    // would be read back as 3.
    _interrupt = TextEditingController(
      text: interruptKa == null
          ? ''
          : plainNumberText((interruptKa * 1000).roundToDouble()),
    );
  }

  /// The field starts from what is registered, written as it is typed here.
  TextEditingController _controller(String key) {
    final value = widget.properties[key];
    final number = parseNumber(value);
    return TextEditingController(
      text: number != null ? plainNumberText(number) : value?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _number.dispose();
    _name.dispose();
    _power.dispose();
    _current.dispose();
    _breaker.dispose();
    _interrupt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      left: 20,
      right: 20,
      top: 12,
      bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
    ),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.circuit == null ? 'Novo circuito' : 'Editar circuito',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(
            'Os valores de potência e corrente são estimativas do circuito.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 14),
          Wrap(
            children: [
              StatusBadge(
                label: widget.outputVoltage == null
                    ? 'Tensão sem leitura atual'
                    : '${formatValue(widget.outputVoltage, decimals: 1)} V medidos no inversor',
                color: widget.outputVoltage == null
                    ? AppTheme.orange
                    : AppTheme.green,
              ),
            ],
          ),
          const SizedBox(height: 14),
          _field(_number, 'Número', hint: 'Ex.: C01'),
          _field(_name, 'Nome', hint: 'Ex.: Iluminação'),
          _field(_power, 'Potência estimada (W)', decimal: true, suffix: 'W'),
          _field(
            _current,
            'Corrente média estimada (A)',
            decimal: true,
            suffix: 'A',
          ),
          _field(
            _breaker,
            'Corrente nominal do disjuntor (A)',
            decimal: true,
            suffix: 'A',
          ),
          _field(
            _interrupt,
            'Capacidade de interrupção (A)',
            decimal: true,
            suffix: 'A',
          ),
          const SizedBox(height: 6),
          FilledButton(
            onPressed: _submit,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
            ),
            child: const Text('Concluir'),
          ),
        ],
      ),
    ),
  );

  Widget _field(
    TextEditingController controller,
    String label, {
    String? hint,
    String? suffix,
    bool decimal = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: controller,
      keyboardType: decimal
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        suffixText: suffix,
      ),
    ),
  );

  double? _numberValue(TextEditingController controller) =>
      parseLocalizedNumber(controller.text);

  void _submit() {
    final number = _number.text.trim();
    final name = _name.text.trim();
    if (number.isEmpty || name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Informe o número e o nome do circuito.')),
      );
      return;
    }
    Navigator.of(context).pop(<String, Object?>{
      'circuit_number': number,
      'label': name,
      'installed_power_w': _numberValue(_power),
      'average_current_a': _numberValue(_current),
      'breaker_rating_a': _numberValue(_breaker),
      'breaker_interrupting_capacity_a': _numberValue(_interrupt),
    });
  }
}
