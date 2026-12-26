import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';

// El visor de HTML no coloca igual que un navegador varias cosas muy usadas en los correos:
// columnas con medida, altos de tabla, anchos mínimos y letra de ancho fijo.

const _mono =
    '"Noto Sans Mono", "DejaVu Sans Mono", "Liberation Mono", "Courier New", monospace';
final _monospace = RegExp(
  r'''(?<!["'\w-])monospace(?!["'\w-])''',
  caseSensitive: false,
);
final _height = RegExp(r'(^|;)\s*height\s*:', caseSensitive: false);
final _minWidth = _measure('min-width');
final _maxWidth = _measure('max-width');
final _width = _measure('width');
final _number = RegExp(r'^\s*([\d.]+)\s*(%|px)?\s*$');

RegExp _measure(String name) =>
    RegExp('(?:^|;)\\s*$name\\s*:\\s*([\\d.]+)(%|px)', caseSensitive: false);

typedef _Size = ({double value, bool percent});

_Size? _size(RegExpMatch? m) {
  final value = double.tryParse(m?[1] ?? '');
  return value == null || value <= 0
      ? null
      : (value: value, percent: m![2] == '%');
}

mixin MailLayout on WidgetFactory {
  final _tables = Expando<List<_Column>>();

  @override
  Map<String, String>? customStylesBuilder(element) {
    final name = element.localName;
    final style = element.attributes['style'];
    if (style != null) {
      var fixed = style.replaceAll(_monospace, _mono);
      // El alto de una tabla es un mínimo: crece con lo que tenga dentro.
      if (const ['table', 'tr', 'td', 'th'].contains(name)) {
        fixed = fixed.replaceAllMapped(_height, (m) => '${m[1]}min-height:');
      }
      // Si el ancho mínimo pasa del máximo, manda el mínimo.
      final least = _size(_minWidth.firstMatch(fixed));
      final most = _size(_maxWidth.firstMatch(fixed));
      if (least != null &&
          most != null &&
          !least.percent &&
          !most.percent &&
          least.value > most.value) {
        fixed = '$fixed;max-width:${least.value}px';
      }
      element.attributes['style'] = fixed;
    }
    // Se apuntan antes de que el visor aplique a cada celda su medida.
    if (name == 'table' &&
        (_width.hasMatch(element.attributes['style'] ?? '') ||
            element.attributes.containsKey('width'))) {
      final rows = element.children.expand(
        (part) => part.localName == 'tr' ? [part] : part.children,
      );
      final cells = [
        for (final row in rows)
          if (row.localName == 'tr') row.children,
      ];
      final columns = _readColumns([
        for (final row in cells)
          [
            for (final cell in row)
              (
                attributes: cell.attributes,
                empty:
                    cell.text.trim().isEmpty &&
                    cell.querySelector('img') == null,
              ),
          ],
      ]);
      if (columns.any((column) => column.size != null)) {
        _tables[element] = columns;
        for (final cell in cells.expand((row) => row)) {
          cell.attributes.remove('width');
          cell.attributes.update(
            'style',
            (style) => style.replaceAll(_width, ';'),
            ifAbsent: () => '',
          );
        }
      }
    }
    // Outlook separa los párrafos con líneas vacías, no con márgenes.
    if (element.classes.contains('MsoNormal')) return const {'margin': '0'};
    if (const ['pre', 'code', 'tt', 'kbd', 'samp'].contains(name)) {
      return const {'font-family': _mono};
    }
    return null;
  }

  // Es el paso por el que pasa cada tabla cuando ya se sabe el sitio que tiene.
  @override
  Widget? buildHorizontalScrollView(BuildTree tree, Widget child) =>
      super.buildHorizontalScrollView(
        tree,
        child is CssSizingHint ? _withColumns(tree, child) : child,
      );

  Widget _withColumns(BuildTree tree, CssSizingHint hint) {
    final holder = hint.child;
    final table = holder is ValignBaselineContainer ? holder.child : null;
    // Una tabla sin ancho propio ya se ajusta a lo que contiene.
    if (table is! HtmlTable || (hint.minWidth ?? 0) <= 0) return hint;
    final cells = table.children.whereType<HtmlTableCell>().toList();
    if (cells.length != table.children.length ||
        cells.any((cell) => cell is HtmlTableCaption)) {
      return hint;
    }
    final columns = _tables[tree.element];
    if (columns == null) return hint;

    final border = table.border;
    final gap = border != null && table.borderCollapse
        ? -border.left.width
        : table.borderSpacing;
    final widths = _share(
      columns,
      hint.maxWidth! -
          table.padding.horizontal -
          (border?.dimensions.horizontal ?? 0) -
          gap * (columns.length + 1),
    );
    if (cells.any((c) => c.columnStart + c.columnSpan > widths.length)) {
      return hint;
    }
    return CssSizingHint(
      maxWidth: hint.maxWidth,
      child: ValignBaselineContainer(
        child: HtmlTable(
          border: border,
          borderCollapse: table.borderCollapse,
          borderSpacing: table.borderSpacing,
          padding: table.padding,
          textDirection: table.textDirection,
          children: [
            for (final cell in cells)
              HtmlTableCell(
                border: cell.border,
                columnSpan: cell.columnSpan,
                columnStart: cell.columnStart,
                rowSpan: cell.rowSpan,
                rowStart: cell.rowStart,
                // El visor reparte a partes iguales el ancho de una celda que ocupa varias
                // columnas: se le pide lo que cabe en la más estrecha y luego se estira.
                child: _CellWidth(
                  max(
                    0,
                    widths
                                .skip(cell.columnStart)
                                .take(cell.columnSpan)
                                .reduce(min) *
                            cell.columnSpan +
                        gap * (cell.columnSpan - 1),
                  ),
                  child: cell.child,
                ),
              ),
            // El visor descarta las celdas vacías, pero su columna ocupa sitio.
            for (final (i, width) in widths.indexed)
              if (width > 0 &&
                  !cells.any((c) => c.columnStart == i && c.columnSpan == 1))
                HtmlTableCell(
                  columnStart: i,
                  rowStart: 0,
                  child: SizedBox(width: width),
                ),
          ],
        ),
      ),
    );
  }
}

typedef _Cell = ({Map<Object, String> attributes, bool empty});

class _Column {
  _Size? size;
  bool empty = true;
}

// Medida que pide cada columna, en su estilo o como atributo, y si tiene algo dentro.
List<_Column> _readColumns(List<List<_Cell>> rows) {
  final columns = <_Column>[];
  final busy = <int>[]; // Filas que una celda de arriba sigue ocupando.
  for (final row in rows) {
    var at = 0;
    for (final cell in row) {
      while (at < busy.length && busy[at] > 0) {
        at++;
      }
      int span(String name) =>
          (int.tryParse(cell.attributes[name] ?? '') ?? 1).clamp(1, 100);
      final wide = span('colspan');
      while (columns.length < at + wide) {
        columns.add(_Column());
        busy.add(0);
      }
      busy.fillRange(at, at + wide, span('rowspan'));
      if (wide == 1) {
        final column = columns[at];
        column.size ??=
            _size(_width.firstMatch(cell.attributes['style'] ?? '')) ??
            _size(_number.firstMatch(cell.attributes['width'] ?? ''));
        column.empty &= cell.empty;
      }
      at += wide;
    }
    for (var i = 0; i < busy.length; i++) {
      busy[i] = max(0, busy[i] - 1);
    }
  }
  return columns;
}

// Reparte el ancho: primero lo que pide cada columna y el resto entre las demás. Si no cabe,
// encoge las que traen medida para que las otras se puedan leer.
List<double> _share(List<_Column> columns, double available) {
  final widths = [
    for (final column in columns)
      switch (column.size) {
        null => 0.0,
        (:final value, percent: true) => value * available / 100,
        (:final value, percent: false) => value,
      },
  ];
  final fixed = widths.fold(0.0, (a, b) => a + b);
  final free = [
    for (final (i, column) in columns.indexed)
      if (column.size == null && !column.empty) i,
  ];
  final hollow = [
    for (final (i, column) in columns.indexed)
      if (column.size == null && column.empty) i,
  ];
  final least = free.length * min(available / columns.length, 160.0);
  final rest = max(least, available - fixed);
  final others = free.isEmpty ? hollow : free;
  // Sin nadie a quien dar el resto, las medidas se estiran hasta llenar la tabla.
  final scale = others.isEmpty || fixed > available - rest
      ? max(0.0, available - (others.isEmpty ? 0 : rest)) / fixed
      : 1.0;
  return [
    for (final (i, width) in widths.indexed)
      others.contains(i) ? rest / others.length : width * scale,
  ];
}

// Ancho que se pide para una celda, sin bajar de su palabra más larga. Cuando el visor ya
// ha repartido las columnas, la celda ocupa la suya entera.
class _CellWidth extends SingleChildRenderObjectWidget {
  final double width;
  const _CellWidth(this.width, {super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCellWidth(width);

  @override
  void updateRenderObject(BuildContext context, _RenderCellWidth object) =>
      object.width = width;
}

class _RenderCellWidth extends RenderProxyBox {
  _RenderCellWidth(this._width);

  double _width;
  set width(double value) {
    if (value == _width) return;
    _width = value;
    markNeedsLayout();
  }

  BoxConstraints _inner(BoxConstraints c) => c.hasTightWidth
      ? c
      : c.tighten(
          width: max(_width, child!.getMinIntrinsicWidth(double.infinity)),
        );

  @override
  double computeMaxIntrinsicWidth(double height) =>
      max(_width, super.computeMinIntrinsicWidth(height));

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      child!.getDryLayout(_inner(constraints));

  @override
  void performLayout() {
    child!.layout(_inner(constraints), parentUsesSize: true);
    size = child!.size;
  }
}
