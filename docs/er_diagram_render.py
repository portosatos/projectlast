"""Generate docs/er-diagram.svg from the schema metadata in meta.json."""
import io, json, sys

META = json.load(io.open(sys.argv[1], encoding="utf-8"))
OUT = sys.argv[2]

# ---------------------------------------------------------------- layout ---
W, HEADER, ROW, GAP, PITCH = 252, 28, 17.5, 46, 342
X0, Y0 = 56, 150

GROUPS = [
    ("Пользователи и роли",    "#2563eb", "#eff4ff"),
    ("Пациенты и справочники", "#0f9d58", "#edf9f1"),
    ("Приёмы и визиты",        "#b45309", "#fdf4e7"),
    ("Содержание визита",      "#7c3aed", "#f5f0ff"),
    ("Услуги и препараты",     "#be123c", "#fdf0f3"),
    ("Счета и оплаты",         "#0e7490", "#ecf7fa"),
    ("Аудит",                  "#475569", "#f1f5f9"),
]

COLUMNS = [
    ["roles", "users", "owners", "veterinarians"],
    ["species", "breeds", "pets", "vaccines"],
    ["appointments", "visits", "vaccinations", "scheduled_exams"],
    ["visit_diagnoses", "diagnosis_catalog", "visit_services", "prescriptions"],
    ["services", "medications", "invoices"],
    ["invoice_items", "payments", "audit_log"],
]

GROUP_OF = {
    "roles": 0, "users": 0, "owners": 0, "veterinarians": 0,
    "species": 1, "breeds": 1, "pets": 1, "vaccines": 1,
    "appointments": 2, "visits": 2, "vaccinations": 2, "scheduled_exams": 2,
    "visit_diagnoses": 3, "diagnosis_catalog": 3, "visit_services": 3,
    "prescriptions": 3,
    "services": 4, "medications": 4, "invoices": 4,
    "invoice_items": 5, "payments": 5,
    "audit_log": 6,
}

TITLES = {
    "roles": "Роли", "users": "Учётные записи", "owners": "Владельцы",
    "veterinarians": "Ветеринары", "audit_log": "Журнал аудита",
    "species": "Виды животных", "breeds": "Породы", "pets": "Пациенты",
    "vaccines": "Вакцины", "appointments": "Записи на приём",
    "visits": "Визиты (мед. карта)", "vaccinations": "Вакцинации",
    "scheduled_exams": "Плановые осмотры", "visit_diagnoses": "Диагнозы визита",
    "diagnosis_catalog": "Справочник диагнозов", "visit_services": "Оказанные услуги",
    "prescriptions": "Назначения", "services": "Прейскурант услуг",
    "medications": "Препараты", "invoices": "Счета",
    "invoice_items": "Позиции счёта", "payments": "Платежи",
}

box = {}          # table -> dict(x, y, h, group, rows)
row_y = {}        # (table, column) -> absolute y of that row's middle

col_h = [sum(HEADER + ROW * len(META["cols"][t]) for t in c) + GAP * (len(c) - 1)
         for c in COLUMNS]
tallest = max(col_h)

for ci, tables in enumerate(COLUMNS):
    x = X0 + ci * PITCH
    y = Y0 + (tallest - col_h[ci]) / 2          # вертикальное центрирование колонки
    for t in tables:
        rows = META["cols"][t]
        h = HEADER + ROW * len(rows)
        box[t] = dict(x=x, y=y, h=h, group=GROUP_OF[t], rows=rows)
        for i, (name, _) in enumerate(rows):
            row_y[(t, name)] = y + HEADER + ROW * i + ROW / 2
        y += h + GAP

CANVAS_W = X0 + len(COLUMNS) * PITCH + 20
CANVAS_H = int(max(b["y"] + b["h"] for b in box.values())) + 70

# ----------------------------------------------------------------- render ---
def esc(s):
    return (s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;"))

out = []
add = out.append
add(f'<svg xmlns="http://www.w3.org/2000/svg" width="{CANVAS_W}" height="{CANVAS_H}" '
    f'viewBox="0 0 {CANVAS_W} {CANVAS_H}" font-family="Helvetica Neue,Helvetica,Arial,sans-serif">')
add('<defs>'
    '<marker id="one" markerWidth="10" markerHeight="10" refX="5" refY="5" orient="auto">'
    '<path d="M5,1 L5,9" stroke="#64748b" stroke-width="1.6" fill="none"/></marker>'
    '<marker id="many" markerWidth="12" markerHeight="12" refX="10" refY="6" orient="auto">'
    '<path d="M1,1 L10,6 L1,11" stroke="#64748b" stroke-width="1.4" fill="none"/></marker>'
    '</defs>')
add(f'<rect width="{CANVAS_W}" height="{CANVAS_H}" fill="#ffffff"/>')

# title
add(f'<text x="{X0}" y="54" font-size="30" font-weight="700" fill="#0f172a">'
    'PawCare — ER-диаграмма базы данных</text>')
add(f'<text x="{X0}" y="82" font-size="15" fill="#475569">'
    f'Ветеринарная клиника · PostgreSQL 12+ · {len(box)} таблиц, '
    f'{len(META["fks"])} внешних ключей, 6 ENUM-типов</text>')

# legend
lx = X0
add(f'<g font-size="12.5" fill="#475569">')
for gname, color, fill in GROUPS:
    add(f'<rect x="{lx}" y="100" width="13" height="13" rx="3" fill="{fill}" stroke="{color}" stroke-width="1.5"/>')
    add(f'<text x="{lx+19}" y="111">{esc(gname)}</text>')
    lx += 20 + len(gname) * 7.0 + 22
add('</g>')

# ------------------------------------------------------------ connections ---
edges = []
for child, ccol, parent, pcol in META["fks"]:
    cb, pb = box[child], box[parent]
    y1 = row_y[(child, ccol)]
    y2 = row_y.get((parent, pcol), pb["y"] + HEADER + ROW / 2)
    if cb["x"] > pb["x"]:                      # child right of parent
        x1, x2 = cb["x"], pb["x"] + W
        dx = max(50, (x1 - x2) / 2)
        d = f'M{x1},{y1:.1f} C{x1-dx:.0f},{y1:.1f} {x2+dx:.0f},{y2:.1f} {x2},{y2:.1f}'
    elif cb["x"] < pb["x"]:                    # child left of parent
        x1, x2 = cb["x"] + W, pb["x"]
        dx = max(50, (x2 - x1) / 2)
        d = f'M{x1},{y1:.1f} C{x1+dx:.0f},{y1:.1f} {x2-dx:.0f},{y2:.1f} {x2},{y2:.1f}'
    else:                                      # same column: loop out left
        off = 26 + 16 * (len([e for e in edges if e[1] == cb["x"]]) % 3)
        x1 = x2 = cb["x"]
        d = (f'M{x1},{y1:.1f} C{x1-off-40:.0f},{y1:.1f} '
             f'{x2-off-40:.0f},{y2:.1f} {x2},{y2:.1f}')
    color = GROUPS[pb["group"]][1]
    edges.append((d, cb["x"], color))

add('<g fill="none" stroke-width="1.5" opacity="0.72">')
for d, _, color in edges:
    add(f'<path d="{d}" stroke="{color}" marker-start="url(#many)" marker-end="url(#one)"/>')
add('</g>')

# ----------------------------------------------------------------- tables ---
for t, b in box.items():
    gname, color, fill = GROUPS[b["group"]]
    x, y, h = b["x"], b["y"], b["h"]
    pk = set(META["pks"].get(t, []))
    fk = {c for (ch, c, _, _) in META["fks"] if ch == t}

    add(f'<g>')
    add(f'<rect x="{x}" y="{y}" width="{W}" height="{h}" rx="7" fill="#ffffff" '
        f'stroke="{color}" stroke-width="1.6"/>')
    add(f'<path d="M{x},{y+HEADER} v-{HEADER-7} a7,7 0 0 1 7,-7 h{W-14} '
        f'a7,7 0 0 1 7,7 v{HEADER-7} z" fill="{color}"/>')
    add(f'<text x="{x+10}" y="{y+19}" font-size="13.5" font-weight="700" '
        f'fill="#ffffff">{esc(t)}</text>')
    add(f'<text x="{x+W-10}" y="{y+19}" font-size="10.5" fill="#ffffff" '
        f'opacity="0.85" text-anchor="end">{esc(TITLES.get(t, ""))}</text>')

    for i, (name, typ) in enumerate(b["rows"]):
        ry = y + HEADER + ROW * i
        if i % 2 == 0:
            add(f'<rect x="{x+1.6}" y="{ry}" width="{W-3.2}" height="{ROW}" fill="{fill}" opacity="0.55"/>')
        mark, weight, tint = "", "400", "#1e293b"
        if name in pk:
            mark, weight = "PK", "700"
        elif name in fk:
            mark, tint = "FK", "#334155"
        add(f'<text x="{x+10}" y="{ry+12.5}" font-size="11.5" font-weight="{weight}" '
            f'fill="{tint}">{esc(name)}</text>')
        add(f'<text x="{x+W-10}" y="{ry+12.5}" font-size="9.5" fill="#94a3b8" '
            f'text-anchor="end">{esc(typ)}</text>')
        if mark:
            add(f'<text x="{x+W-54}" y="{ry+12.5}" font-size="8.5" font-weight="700" '
                f'fill="{color}" text-anchor="end">{mark}</text>')
    add('</g>')

add(f'<text x="{X0}" y="{CANVAS_H-28}" font-size="12" fill="#64748b">'
    'PK — первичный ключ · FK — внешний ключ · линия идёт от «многих» (стрелка) к «одному» (засечка). '
    'audit_log намеренно без внешних ключей: журнал должен переживать удаление записей.</text>')
add('</svg>')

io.open(OUT, "w", encoding="utf-8", newline="\n").write("\n".join(out))
print(f"{OUT}: {CANVAS_W}x{CANVAS_H}, {len(box)} tables, {len(edges)} edges")
