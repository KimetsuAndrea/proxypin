/*
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      https://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import 'package:flutter/material.dart';
import 'package:proxypin/network/components/manager/rewrite_rule.dart';
import 'package:proxypin/ui/component/widgets.dart';

/// Editor for the body "Replace only" mode: swap the text matched by each "Replace" with its "With"
/// and leave the rest of the body untouched. Any number of pairs can be added, they are applied from
/// top to bottom.
/// e.g. Replace `"coin":10,` With `"coin":99999,`
/// Shared by the desktop and mobile rewrite screens.
class ReplaceOnlyEditor extends StatefulWidget {
  final RewriteItem item;

  const ReplaceOnlyEditor({super.key, required this.item});

  @override
  State<ReplaceOnlyEditor> createState() => _ReplaceOnlyEditorState();
}

class _PairRow {
  final ReplacePair pair;
  final TextEditingController find;
  final TextEditingController replacement;

  _PairRow(this.pair)
      : find = TextEditingController(text: pair.find),
        replacement = TextEditingController(text: pair.replacement);

  void dispose() {
    find.dispose();
    replacement.dispose();
  }
}

class _ReplaceOnlyEditorState extends State<ReplaceOnlyEditor> {
  late final List<_PairRow> _rows = widget.item.replacePairs.map(_PairRow.new).toList();

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  /// Write every pair back to the item being edited.
  void _commit() => widget.item.replacePairs = _rows.map((row) => row.pair).toList();

  void _add() {
    setState(() => _rows.add(_PairRow(ReplacePair())));
    _commit();
  }

  void _remove(_PairRow row) {
    setState(() => _rows.remove(row));
    // The text fields are still on screen until the next frame
    WidgetsBinding.instance.addPostFrameCallback((_) => row.dispose());
    _commit();
  }

  InputDecoration _decoration(String label, String hint) =>
      InputDecoration(labelText: label, hintText: hint, isDense: true, border: const OutlineInputBorder());

  Widget _card(int index, _PairRow row) {
    final pair = row.pair;
    return Container(
        key: ObjectKey(row),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
        decoration: BoxDecoration(
            border: Border.all(color: Theme.of(context).dividerColor), borderRadius: BorderRadius.circular(6)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('Replace ${index + 1}', style: const TextStyle(fontWeight: FontWeight.w500)),
            const Spacer(),
            if (_rows.length > 1)
              IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Remove',
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () => _remove(row)),
          ]),
          TextField(
              controller: row.find,
              minLines: 2,
              maxLines: 6,
              decoration: _decoration('Replace', '"coin":10,'),
              onChanged: (value) {
                pair.find = value;
                _commit();
              }),
          const SizedBox(height: 12),
          TextField(
              controller: row.replacement,
              minLines: 2,
              maxLines: 6,
              decoration: _decoration('With', '"coin":99999,'),
              onChanged: (value) {
                pair.replacement = value;
                _commit();
              }),
          Row(children: [
            const Text('Regex'),
            SwitchWidget(
                value: pair.regex,
                scale: 0.8,
                onChanged: (value) {
                  setState(() => pair.regex = value);
                  _commit();
                }),
            Expanded(
                child: Text(
                    pair.regex
                        ? 'Replace is a regular expression, With can use \$1, \$2 for groups.'
                        : 'Replace is matched as plain text.',
                    style: const TextStyle(fontSize: 12, color: Colors.grey))),
          ]),
        ]));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < _rows.length; i++) _card(i, _rows[i]),
          OutlinedButton.icon(onPressed: _add, icon: const Icon(Icons.add, size: 18), label: const Text('Add replace')),
          const SizedBox(height: 8),
          const Text(
              'Applied from top to bottom. Spaces around : and , are matched flexibly, so "coin": 10, also finds '
              '"coin":10,. A line break at the very end of a box is ignored.',
              style: TextStyle(fontSize: 12, color: Colors.grey)),
        ]));
  }
}
