import type { ReactNode } from 'react';
import { Card, Container, Section, Stack } from '@innovasci/ui';
import { getPublicPage } from '@/lib/content';
import { isApprovedDataKey } from '@/lib/publicContent.mjs';
import { DataBlock } from './DataBlock';

export interface PublicPageProps {
  slug: string;
  title: string;
  lead: string;
  defaultKeys: string[];
  children?: ReactNode;
}

/**
 * Compose a public page from the published content blocks. A block may only
 * render an approved data key; a data-rendered page never renders editorial
 * copy, so a fee, date or catalogue value cannot be overridden in the CMS.
 */
export async function PublicPage({ slug, title, lead, defaultKeys, children }: PublicPageProps) {
  const { page, blocks } = await getPublicPage(slug);
  const isDataRendered = page?.is_data_rendered ?? true;

  const blockKeys = blocks
    .filter(block => block.source === 'data' && isApprovedDataKey(block.data_key))
    .map(block => block.data_key as string);
  const dataKeys = blockKeys.length > 0 ? [...new Set(blockKeys)] : defaultKeys;

  const editorial = isDataRendered
    ? []
    : blocks.filter(block => block.source === 'editorial' && block.body);

  return (
    <Section variant="default" size="lg">
      <Container size="xl">
        <Stack gap={8}>
          <Stack gap={3} style={{ maxWidth: '760px' }}>
            <h1
              style={{
                fontFamily: 'var(--font-display)',
                fontSize: '2.25rem',
                fontWeight: 700,
                color: 'var(--colour-text, #102A72)',
                margin: 0,
              }}
            >
              {page?.title ?? title}
            </h1>
            <p style={{ fontSize: '1.125rem', color: 'rgba(16, 42, 114, 0.72)', margin: 0 }}>
              {lead}
            </p>
          </Stack>

          {editorial.map(block => (
            <Card key={block.id} variant="outlined" padding="lg">
              <p style={{ margin: 0, whiteSpace: 'pre-wrap', lineHeight: 1.7 }}>{block.body}</p>
            </Card>
          ))}

          {dataKeys.map(dataKey => (
            <DataBlock key={dataKey} dataKey={dataKey} slug={slug} />
          ))}

          {dataKeys.length === 0 && editorial.length === 0 ? children : null}
        </Stack>
      </Container>
    </Section>
  );
}
