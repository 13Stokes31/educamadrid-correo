#!/usr/bin/env python3
"""Dibuja los iconos del panel: un sobre de línea fina y, arriba a la derecha, una
circunferencia con los mensajes sin leer, de 1 a 99 y «99+». Nada va relleno, así que se ve el
color del panel, sea claro u oscuro. El sobre es siempre el mismo y está en el mismo sitio: el
número solo se le pone encima. Plasma pinta las líneas con el color de su texto; en Windows lo
hace windows/runner/tray.cpp, que lee estos mismos trazos.

Los de Windows son aparte porque allí el icono suele medir 16 píxeles: van en esa cuadrícula,
para que las líneas caigan justas, y con el número más grande.

Van hechos de antemano porque los paneles piden un archivo, no un dibujo. Necesita fontTools
y skia-pathops (paquetes python-fonttools y python-skia-pathops)."""
from dataclasses import dataclass
from pathlib import Path

import pathops
from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

RAIZ = Path(__file__).resolve().parents[2]


@dataclass
class Medidas:
    salida: str
    # El lado de la cuadrícula.
    lado: int
    # El sobre: izquierda, arriba, derecha, abajo, grosor de su línea y punta del cierre.
    sobre: tuple
    # La circunferencia: centro, radio por fuera, grosor y separación del sobre.
    aro: tuple
    # Altura y anchura del número, según cuántas cifras tenga.
    numero: dict


LINUX = Medidas(
    "linux/bandeja/icons",
    22,
    (1, 4, 21, 19, 1.25, 11.8),
    (15.3, 6.7, 6.7, 1.15, 0.9),
    {1: (8, 1), 2: (6.3, 0.84), 3: (5.1, 0.72)},
)
WINDOWS = Medidas(
    "windows/bandeja",
    16,
    (0, 4, 16, 15, 1, 10),
    (10, 6, 6, 1, 1),
    {1: (8, 1), 2: (7, 0.8), 3: (5.4, 0.62)},
)

letra = TTFont(Path(__file__).with_name("SchibstedGrotesk.ttf"))
letra = instantiateVariableFont(letra, {"wght": 800})
dibujos, nombres = letra.getGlyphSet(), letra.getBestCmap()


def linea(puntos, grosor):
    camino = pathops.Path()
    pluma = camino.getPen()
    pluma.moveTo(puntos[0])
    for punto in puntos[1:]:
        pluma.lineTo(punto)
    pluma.endPath()
    camino.stroke(grosor, pathops.LineCap.SQUARE_CAP, pathops.LineJoin.MITER_JOIN, 4)
    return camino


def sobre(izquierda, arriba, derecha, abajo, grosor, punta):
    # La línea se dibuja a los dos lados: se mete medio grosor para no salirse.
    m = grosor / 2
    a, b, c, d = izquierda + m, arriba + m, derecha - m, abajo - m
    borde = linea([(a, b), (c, b), (c, d), (a, d), (a, b)], grosor)
    # Empieza dentro del borde: si no, las puntas asoman por las esquinas.
    cierre = linea([(a + 0.6, b + 0.75), ((a + c) / 2, punta), (c - 0.6, b + 0.75)], grosor)
    return pathops.op(borde, cierre, pathops.PathOp.UNION)


def circulo(x, y, r):
    camino, k = pathops.Path(), r * 0.5523
    pluma = camino.getPen()
    pluma.moveTo((x + r, y))
    pluma.curveTo((x + r, y + k), (x + k, y + r), (x, y + r))
    pluma.curveTo((x - k, y + r), (x - r, y + k), (x - r, y))
    pluma.curveTo((x - r, y - k), (x - k, y - r), (x, y - r))
    pluma.curveTo((x + k, y - r), (x + r, y - k), (x + r, y))
    pluma.closePath()
    return camino


def numero(pluma, texto, x, y, alto, ancho):
    caja = BoundsPen(dibujos)
    dibujos[nombres[ord("8")]].draw(caja)
    _, abajo, _, arriba = caja.bounds
    escala = alto / (arriba - abajo)
    lugar, letras = 0, []
    for c in texto:
        letras.append((nombres[ord(c)], lugar))
        lugar += letra["hmtx"][nombres[ord(c)]][0] - 20
    caja = BoundsPen(dibujos)
    for nombre, desde in letras:
        dibujos[nombre].draw(TransformPen(caja, (1, 0, 0, 1, desde, 0)))
    medio = (caja.bounds[0] + caja.bounds[2]) / 2
    for nombre, desde in letras:
        dibujos[nombre].draw(
            TransformPen(
                pluma,
                (escala * ancho, 0, 0, -escala, x + (desde - medio) * escala * ancho, y + (abajo + arriba) / 2 * escala),
            )
        )


def guarda(m, nombre, texto):
    pluma = SVGPathPen(dibujos, ntos=lambda n: f"{n:.2f}".rstrip("0").rstrip("."))
    dibujo = sobre(*m.sobre)
    if texto:
        x, y, radio, grosor, hueco = m.aro
        dibujo = pathops.op(dibujo, circulo(x, y, radio + hueco), pathops.PathOp.DIFFERENCE)
        aro = pathops.op(circulo(x, y, radio), circulo(x, y, radio - grosor), pathops.PathOp.DIFFERENCE)
        dibujo = pathops.op(dibujo, aro, pathops.PathOp.UNION)
        numero(pluma, texto, x, y, *m.numero[len(texto)])
    dibujo.draw(pluma)
    (RAIZ / m.salida / f"{nombre}.svg").write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{m.lado}" height="{m.lado}" viewBox="0 0 {m.lado} {m.lado}">\n'
        '  <defs><style id="current-color-scheme" type="text/css">.ColorScheme-Text { color: #232629; }</style></defs>\n'
        f'  <path class="ColorScheme-Text" fill="currentColor" d="{pluma.getCommands()}"/>\n</svg>\n'
    )


for medidas in LINUX, WINDOWS:
    (RAIZ / medidas.salida).mkdir(parents=True, exist_ok=True)
    guarda(medidas, "buzon-panel-0", "")
    for n in range(1, 100):
        guarda(medidas, f"buzon-panel-{n}", str(n))
    guarda(medidas, "buzon-panel-100", "99+")
