const encoder = new TextEncoder()
const escapeXml = (value) => String(value ?? '').replace(/[&<>"']/g, (character) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&apos;' }[character]))
const safeCell = (value) => /^[=+\-@]/.test(String(value ?? '')) ? `'${value}` : value
const cleanText = (value) => String(safeCell(value ?? '')).replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F]/g, '')

function crc32(bytes) {
  let crc = 0xFFFFFFFF
  for (const byte of bytes) {
    crc ^= byte
    for (let bit = 0; bit < 8; bit += 1) crc = (crc >>> 1) ^ (0xEDB88320 & -(crc & 1))
  }
  return (crc ^ 0xFFFFFFFF) >>> 0
}

function uint16(target, offset, value) { target[offset] = value & 0xFF; target[offset + 1] = (value >>> 8) & 0xFF }
function uint32(target, offset, value) { target[offset] = value & 0xFF; target[offset + 1] = (value >>> 8) & 0xFF; target[offset + 2] = (value >>> 16) & 0xFF; target[offset + 3] = (value >>> 24) & 0xFF }

function zip(files) {
  const local = []; const central = []; let offset = 0
  for (const file of files) {
    const name = encoder.encode(file.name); const data = encoder.encode(file.content); const crc = crc32(data)
    const localHeader = new Uint8Array(30 + name.length)
    uint32(localHeader, 0, 0x04034B50); uint16(localHeader, 4, 20); uint32(localHeader, 14, crc); uint32(localHeader, 18, data.length); uint32(localHeader, 22, data.length); uint16(localHeader, 26, name.length); localHeader.set(name, 30)
    local.push(localHeader, data)
    const centralHeader = new Uint8Array(46 + name.length)
    uint32(centralHeader, 0, 0x02014B50); uint16(centralHeader, 4, 20); uint16(centralHeader, 6, 20); uint32(centralHeader, 16, crc); uint32(centralHeader, 20, data.length); uint32(centralHeader, 24, data.length); uint16(centralHeader, 28, name.length); uint32(centralHeader, 42, offset); centralHeader.set(name, 46)
    central.push(centralHeader); offset += localHeader.length + data.length
  }
  const centralSize = central.reduce((size, part) => size + part.length, 0); const end = new Uint8Array(22)
  uint32(end, 0, 0x06054B50); uint16(end, 8, files.length); uint16(end, 10, files.length); uint32(end, 12, centralSize); uint32(end, 16, offset)
  return new Blob([...local, ...central, end], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' })
}

const columnName = (index) => { let value = index + 1; let name = ''; while (value) { value -= 1; name = String.fromCharCode(65 + (value % 26)) + name; value = Math.floor(value / 26) } return name }
const cell = (value, reference, style = '') => `<c r="${reference}" t="inlineStr"${style}><is><t xml:space="preserve">${escapeXml(cleanText(value))}</t></is></c>`
const safeSheetName = (name, index) => (String(name || `Hoja ${index + 1}`).replace(/[\\/:*?\[\]]/g, ' ').slice(0, 31) || `Hoja ${index + 1}`)

export function downloadExcelWorkbook(filename, sheets) {
  const normalized = sheets.map((sheet, index) => ({ ...sheet, name: safeSheetName(sheet.name, index) }))
  const files = [
    { name: '[Content_Types].xml', content: `<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>${normalized.map((_, index) => `<Override PartName="/xl/worksheets/sheet${index + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>`).join('')}</Types>` },
    { name: '_rels/.rels', content: '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>' },
    { name: 'xl/workbook.xml', content: `<?xml version="1.0" encoding="UTF-8"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>${normalized.map((sheet, index) => `<sheet name="${escapeXml(sheet.name)}" sheetId="${index + 1}" r:id="rId${index + 1}"/>`).join('')}</sheets></workbook>` },
    { name: 'xl/_rels/workbook.xml.rels', content: `<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">${normalized.map((_, index) => `<Relationship Id="rId${index + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${index + 1}.xml"/>`).join('')}<Relationship Id="rId${normalized.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>` },
    { name: 'xl/styles.xml', content: '<?xml version="1.0" encoding="UTF-8"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="1"><fill><patternFill patternType="none"/></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="2"><xf xfId="0"/><xf xfId="0" applyFont="1" fontId="1"/></cellXfs></styleSheet>' },
  ]
  normalized.forEach((sheet, sheetIndex) => {
    const headers = [...new Set((sheet.rows ?? []).flatMap((row) => Object.keys(row)))]
    const header = `<row r="1">${headers.map((item, index) => cell(item, `${columnName(index)}1`, ' s="1"')).join('')}</row>`
    const rows = (sheet.rows ?? []).map((row, rowIndex) => `<row r="${rowIndex + 2}">${headers.map((item, columnIndex) => cell(row[item], `${columnName(columnIndex)}${rowIndex + 2}`)).join('')}</row>`).join('')
    files.push({ name: `xl/worksheets/sheet${sheetIndex + 1}.xml`, content: `<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>${header}${rows}</sheetData></worksheet>` })
  })
  const url = URL.createObjectURL(zip(files)); const link = document.createElement('a'); link.href = url; link.download = filename.replace(/\.[^.]+$/, '') + '.xlsx'; link.click(); URL.revokeObjectURL(url)
}
