# Gera as três camadas do ícone: as fatias de um cilindro de banco, cada vez mais fundas.
# Uso: python3 make-layers.py  (grava em AppIcon.icon/Assets)
from pathlib import Path

CX, THICK = 512, 62
# Cada fatia é um pouco mais estreita e mais funda que a de cima: da consulta ao disco.
discs = [  # (nome, centro y da face, raio horizontal, cor da face, cor da lateral)
    ("superficie", 292, 300, "#7FE3D6", "#3FA89C"),
    ("meio", 474, 268, "#86AEFF", "#4A72CC"),
    ("fundo", 648, 236, "#9A7CF0", "#5D43B5"),
]

out = Path(__file__).parent / "AppIcon.icon" / "Assets"
for name, cy, RX, face, side in discs:
    RY = round(RX * 0.36)
    left, right, bottom = CX - RX, CX + RX, cy + THICK
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <path d="M{left} {cy} L{left} {bottom} A{RX} {RY} 0 0 0 {right} {bottom} L{right} {cy} Z" fill="{side}"/>
  <ellipse cx="{CX}" cy="{cy}" rx="{RX}" ry="{RY}" fill="{face}"/>
</svg>
'''
    (out / f"{name}.svg").write_text(svg)
    print(name, "ok")
