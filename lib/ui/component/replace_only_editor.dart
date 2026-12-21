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

/// Editor for the body "Replace only" mode: swap the text matched by [RewriteItem.key]
/// ("Replace") with [RewriteItem.value] ("With") and leave the rest of the body untouched.
/// e.g. Replace `"coin":10,` With `"coin":99999,`
/// Shared by the desktop and mobile rewrite screens.
class ReplaceOnlyEditor extends StatefulWidget {
  final RewriteItem item;

  const ReplaceOnlyEditor({super.key, required this.item});

  @override
  State<ReplaceOnlyEditor> createState() => _ReplaceOnlyEditorState();
}

class _ReplaceOnlyEditorState extends State<ReplaceOnlyEditor> {
  late final TextEditingController _find = TextEditingController(text: widget.item.key ?? '');
  late final TextEditingController _with = TextEditingController(text: widget.item.value ?? '');

  @override
  void dispose() {
    _find.dispose();
    _with.dispose();
    super.dispose();
  }

  InputDecoration _decoration(String label, String hint) =>
      InputDecoration(labelText: label, hintText: hint, isDense: true, border: const OutlineInputBorder());

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
              controller: _find,
              minLines: 2,
              maxLines: 6,
              decoration: _decoration('Replace', '"coin":10,'),
              onChanged: (value) => item.key = value),
          const SizedBox(height: 12),
          TextField(
              controller: _with,
              minLines: 2,
              maxLines: 6,
              decoration: _decoration('With', '"coin":99999,'),
              onChanged: (value) => item.value = value),
          const SizedBox(height: 6),
          const Text('Spaces around : and , are matched flexibly, so "coin": 10, also finds "coin":10,. '
              'A line break at the very end of either box is ignored.',
              style: TextStyle(fontSize: 12, color: Colors.grey)),
          SwitchWidget(
              title: 'Regex',
              subtitle: 'Off: match the text exactly. On: Replace is a regular expression and With can use \$1, \$2 for groups.',
              value: item.replaceRegex,
              onChanged: (value) => item.replaceRegex = value),
        ]));
  }
}
