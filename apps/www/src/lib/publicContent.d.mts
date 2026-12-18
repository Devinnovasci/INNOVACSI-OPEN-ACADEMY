export const APPROVED_DATA_KEYS: readonly string[];
export const LEVEL_ORDER: readonly string[];

export function isApprovedDataKey(key: unknown): boolean;
export function formatMoney(amountMinor: unknown, currency: unknown): string;
export function formatDate(value: unknown): string;
export function formatDateTime(value: unknown): string;

export interface CatalogueLevel {
  level: string;
  order: number;
  weeks: number;
}

export interface CatalogueFamily {
  code: string;
  name: string;
  levels: CatalogueLevel[];
}

export interface CatalogueDomain {
  code: string;
  name: string;
  families: CatalogueFamily[];
}

export function groupCatalogue(rows: unknown): CatalogueDomain[];

export interface IntakeFamily {
  code: string;
  name: string;
  domain: string;
  status: string;
  runStartsOn: unknown;
}

export interface IntakeGroup {
  id: string;
  label: string;
  startsOn: unknown;
  applicationsOpenOn: unknown;
  families: IntakeFamily[];
  counts: Record<string, number>;
}

export function groupIntakes(rows: unknown): IntakeGroup[];
export function summariseEligibility(eligibility: unknown): string;
export function sortByStart<T>(rows: T[] | null | undefined): T[];
export function settingText(value: unknown): string;
export function contactValue(rows: unknown, name: string): string;
export function levelLabel(level: unknown): string;
