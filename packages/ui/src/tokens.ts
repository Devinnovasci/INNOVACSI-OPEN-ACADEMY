import tokens from '../brand.tokens.json';

export type BrandTokens = typeof tokens;

export const brand = tokens;

/** The seven colours are the only colours in the product (J §4, D86). */
export const colours = tokens.colour;

export function cssVariables(): string {
  const lines: string[] = [];
  for (const [name, value] of Object.entries(tokens.colour)) {
    lines.push(`  --colour-${kebab(name)}: ${value};`);
  }
  for (const [name, tint] of Object.entries(tokens.tint)) {
    for (const [kind, value] of Object.entries(tint)) {
      lines.push(`  --tint-${kebab(name)}-${kind}: ${value};`);
    }
  }
  for (const [name, value] of Object.entries(tokens.semantic)) {
    lines.push(`  --${kebab(name)}: ${value};`);
  }
  for (const [name, value] of Object.entries(tokens.type.scale)) {
    lines.push(`  --type-${name}: ${value};`);
  }
  for (const [name, value] of Object.entries(tokens.radius)) {
    lines.push(`  --radius-${name}: ${value};`);
  }
  for (const [name, value] of Object.entries(tokens.motion)) {
    lines.push(`  --motion-${name}: ${value};`);
  }
  return `:root {\n${lines.join('\n')}\n}`;
}

function kebab(value: string): string {
  return value.replace(/[A-Z]/g, (letter) => `-${letter.toLowerCase()}`);
}
