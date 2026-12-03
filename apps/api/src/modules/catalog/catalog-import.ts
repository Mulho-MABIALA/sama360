import ExcelJS from 'exceljs';

/** Une ligne lue dans le fichier du commerçant, avant contrôle. */
export interface ImportRow {
  /** Numéro de ligne dans le fichier (comme Excel l'affiche). */
  line: number;
  name: string;
  price: string;
  cost: string;
  stock: string;
  category: string;
  barcode: string;
}

/** Colonnes reconnues, avec les noms que les commerçants utilisent souvent. */
const COLUMNS: Record<keyof Omit<ImportRow, 'line'>, string[]> = {
  name: ['nom', 'article', 'produit', 'designation', 'libelle', 'nom du produit', 'nom de l article'],
  price: ['prix de vente', 'prix', 'pv', 'prix vente', 'prix unitaire', 'prix de vente unitaire'],
  cost: ['prix d achat', 'cout', 'pa', 'prix achat', 'cout d achat', 'prix de revient'],
  stock: ['stock', 'quantite', 'qte', 'qty', 'en stock', 'stock initial', 'quantite en stock'],
  category: ['categorie', 'famille', 'rayon', 'type'],
  barcode: ['code barres', 'code barre', 'codebarre', 'ean', 'barcode', 'code'],
};

/** « Prix d'achat * » → « prix d achat » (sans accents, ponctuation ni astérisque). */
export const norm = (s: string) =>
  s
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ' ')
    .trim();

/** Fichier modèle à remplir : une feuille Articles (avec deux exemples) et une feuille Aide. */
export async function buildTemplate(categories: string[]): Promise<Buffer> {
  const wb = new ExcelJS.Workbook();
  wb.creator = 'XIM';
  const ws = wb.addWorksheet('Articles', { views: [{ state: 'frozen', ySplit: 1 }] });
  ws.columns = [
    { header: 'Nom', key: 'name', width: 34 },
    { header: 'Prix de vente', key: 'price', width: 16 },
    { header: "Prix d'achat", key: 'cost', width: 16 },
    { header: 'Stock', key: 'stock', width: 10 },
    { header: 'Catégorie', key: 'category', width: 22 },
    { header: 'Code-barres', key: 'barcode', width: 18 },
  ];
  const head = ws.getRow(1);
  head.font = { bold: true, color: { argb: 'FFFFFFFF' } };
  head.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF0A7E4F' } };
  head.height = 22;
  const cat = categories[0] ?? 'Alimentation';
  ws.addRow({ name: 'Exemple : Riz parfumé 5 kg', price: 4500, cost: 3800, stock: 20, category: cat, barcode: '' });
  ws.addRow({
    name: 'Exemple : Huile 1 L',
    price: 1500,
    cost: 1250,
    stock: 48,
    category: cat,
    barcode: '6001234567890',
  });
  for (const r of [2, 3]) ws.getRow(r).font = { italic: true, color: { argb: 'FF667085' } };
  ws.getColumn('barcode').numFmt = '@';

  const help = wb.addWorksheet('Aide');
  help.getColumn(1).width = 100;
  [
    'Comment remplir ce fichier',
    '',
    '1. Une ligne par article, dans la feuille « Articles ». Remplacez ou effacez les 2 exemples.',
    '2. Obligatoire : Nom et Prix de vente (en francs, sans espaces ni « F » si possible).',
    "3. Prix d'achat : ce que l'article vous coûte. XIM s'en sert pour calculer vos bénéfices.",
    '4. Stock : la quantité que vous avez aujourd’hui (0 si aucune).',
    `5. Catégorie : une des vôtres (${categories.slice(0, 8).join(', ') || 'aucune pour l’instant'}) ou une nouvelle : elle sera créée.`,
    '6. Code-barres : facultatif, pour scanner en caisse.',
    '',
    'Ensuite, dans XIM : Stock → Importer → choisissez ce fichier. XIM vous montre ce qui va être ajouté',
    'et les lignes à corriger avant de valider. Vous pouvez aussi importer un fichier CSV.',
  ].forEach((t, i) => {
    const c = help.getCell(i + 1, 1);
    c.value = t;
    if (i === 0) c.font = { bold: true, size: 14 };
  });
  return Buffer.from(await wb.xlsx.writeBuffer());
}

/** Lit un fichier Excel (.xlsx) ou CSV et rend ses lignes, colonnes reconnues par leur titre. */
export async function readSheet(buf: Buffer, filename: string): Promise<{ rows: ImportRow[]; missing: string[] }> {
  const grid: string[][] = /\.csv$|\.txt$/i.test(filename) ? readCsv(buf) : await readXlsx(buf);
  // La ligne de titres : la première qui contient un nom et un prix
  let headerAt = -1;
  let map: Partial<Record<keyof Omit<ImportRow, 'line'>, number>> = {};
  for (let i = 0; i < Math.min(grid.length, 15) && headerAt < 0; i++) {
    const m: typeof map = {};
    grid[i].forEach((cell, col) => {
      const n = norm(cell ?? '');
      for (const [key, names] of Object.entries(COLUMNS) as [keyof typeof COLUMNS, string[]][]) {
        if (m[key] === undefined && names.includes(n)) m[key] = col;
      }
    });
    if (m.name !== undefined && m.price !== undefined) {
      headerAt = i;
      map = m;
    }
  }
  if (headerAt < 0) return { rows: [], missing: ['Nom', 'Prix de vente'] };
  const at = (r: string[], k: keyof typeof COLUMNS) => (map[k] === undefined ? '' : (r[map[k]!] ?? '').trim());
  const rows: ImportRow[] = [];
  for (let i = headerAt + 1; i < grid.length; i++) {
    const r = grid[i];
    if (r.every((c) => !(c ?? '').trim())) continue;
    const name = at(r, 'name');
    // Les deux lignes d'exemple du modèle sont ignorées
    if (/^exemple\s*:/i.test(name)) continue;
    rows.push({
      line: i + 1,
      name,
      price: at(r, 'price'),
      cost: at(r, 'cost'),
      stock: at(r, 'stock'),
      category: at(r, 'category'),
      barcode: at(r, 'barcode'),
    });
  }
  return { rows, missing: [] };
}

async function readXlsx(buf: Buffer): Promise<string[][]> {
  const wb = new ExcelJS.Workbook();
  // ExcelJS attend un ArrayBuffer-like : la copie évite les écarts de type entre versions de Node
  await wb.xlsx.load(Uint8Array.from(buf).buffer);
  const ws = wb.worksheets.find((w) => w.rowCount > 0 && w.name !== 'Aide') ?? wb.worksheets[0];
  if (!ws) return [];
  const out: string[][] = [];
  ws.eachRow({ includeEmpty: true }, (row, n) => {
    const cells: string[] = [];
    row.eachCell({ includeEmpty: true }, (cell, col) => {
      cells[col - 1] = cellText(cell.value);
    });
    out[n - 1] = cells;
  });
  return Array.from(out, (r) => Array.from(r ?? [], (c) => c ?? ''));
}

function cellText(v: ExcelJS.CellValue): string {
  if (v === null || v === undefined) return '';
  if (typeof v === 'number') return String(v);
  if (typeof v === 'string') return v;
  if (typeof v === 'boolean') return v ? '1' : '0';
  if (v instanceof Date) return v.toISOString().slice(0, 10);
  if (typeof v === 'object') {
    if ('result' in v && v.result !== undefined) return cellText(v.result as ExcelJS.CellValue);
    if ('richText' in v) return v.richText.map((t) => t.text).join('');
    if ('text' in v) return String(v.text);
  }
  return String(v);
}

/** CSV d'Excel : séparateur « ; » (Excel en français) ou « , », guillemets doublés. */
export function readCsv(buf: Buffer): string[][] {
  let text = buf.toString('utf8');
  if (text.includes('�')) text = buf.toString('latin1');
  text = text.replace(/^﻿/, '');
  const first = text.split(/\r?\n/, 1)[0] ?? '';
  const sep = (first.match(/;/g)?.length ?? 0) >= (first.match(/,/g)?.length ?? 0) ? ';' : ',';
  const rows: string[][] = [];
  let row: string[] = [];
  let cell = '';
  let quoted = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (quoted) {
      if (ch === '"' && text[i + 1] === '"') {
        cell += '"';
        i++;
      } else if (ch === '"') quoted = false;
      else cell += ch;
    } else if (ch === '"') quoted = true;
    else if (ch === sep) {
      row.push(cell);
      cell = '';
    } else if (ch === '\n' || ch === '\r') {
      if (ch === '\r' && text[i + 1] === '\n') i++;
      row.push(cell);
      rows.push(row);
      row = [];
      cell = '';
    } else cell += ch;
  }
  if (cell || row.length) {
    row.push(cell);
    rows.push(row);
  }
  return rows;
}

/** « 1 500 F », « 1.500 », « 1500,00 » → 1500 ; vide → null ; illisible → NaN. */
export function parseMoney(s: string): number | null {
  const t = s.replace(/\s| | |f\s*cfa|fcfa|f$/gi, '');
  if (!t) return null;
  // « 1500,00 » / « 1500.00 » : décimales ignorées ; « 1.500 » / « 1,500 » : séparateur de milliers
  const m = t.match(/^(\d+(?:[.,]\d{3})*)(?:[.,](\d{1,2}))?$/);
  if (!m) return Number.NaN;
  return Math.round(Number(m[1].replace(/[.,]/g, '') + (m[2] ? `.${m[2]}` : '')));
}

/** « 12 », « 2,5 », « 2.5 » → nombre ; vide → null ; illisible → NaN. */
export function parseQty(s: string): number | null {
  const t = s.replace(/\s| | /g, '').replace(',', '.');
  if (!t) return null;
  return /^\d+(\.\d+)?$/.test(t) ? Number(t) : Number.NaN;
}
