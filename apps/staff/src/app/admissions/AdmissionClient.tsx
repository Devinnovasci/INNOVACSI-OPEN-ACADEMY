'use client';

import * as React from 'react';
import { getClient } from '@innovasci/auth/client';
import { Alert, Button, Card, Container, Section, Select, Stack, Textarea } from '@innovasci/ui';

type Row = {
  application_id: string;
  family_name: string;
  level: string;
  kind: string;
  intake_label: string;
  entry_level: string;
  status: string;
  legal_name: string | null;
  display_name: string | null;
  submitted_at: string | null;
};

type Choice = { decision: string; reason: string };

export default function AdmissionClient({ userId }: { userId: string }) {
  const [rows, setRows] = React.useState<Row[]>([]);
  const [choices, setChoices] = React.useState<Record<string, Choice>>({});
  const [error, setError] = React.useState<string | null>(null);
  const [message, setMessage] = React.useState<string | null>(null);

  const load = React.useCallback(async () => {
    const { data, error: loadError } = await getClient()
      .from('admission_queue')
      .select('*')
      .order('submitted_at', { ascending: true });
    if (loadError) setError(loadError.message);
    else setRows((data ?? []) as Row[]);
  }, []);

  React.useEffect(() => {
    load();
  }, [load]);

  async function decide(applicationId: string) {
    const choice = choices[applicationId];
    if (!choice) return;
    setError(null);
    setMessage(null);
    const { error: decideError } = await getClient().rpc('decide_application', {
      p_application_id: applicationId,
      p_decision: choice.decision,
      p_reason: choice.reason || null,
      p_programme_lead_signoff_by: userId,
    });
    if (decideError) setError(decideError.message);
    else {
      setMessage('Decision recorded.');
      load();
    }
  }

  function update(applicationId: string, patch: Partial<Choice>) {
    setChoices(current => ({
      ...current,
      [applicationId]: {
        decision: current[applicationId]?.decision ?? 'admitted',
        reason: current[applicationId]?.reason ?? '',
        ...patch,
      },
    }));
  }

  return (
    <Section variant="default" size="lg">
      <Container size="xl">
        <Stack gap={6}>
          <h1>Admissions</h1>
          {error && <Alert variant="error">{error}</Alert>}
          {message && <Alert variant="success">{message}</Alert>}
          {rows.length === 0 && <p>No applications waiting.</p>}
          {rows.map(row => (
            <Card key={row.application_id} variant="outlined" padding="lg">
              <Stack gap={4}>
                <strong>
                  {row.family_name} · {row.level} · {row.intake_label}
                </strong>
                <div>
                  {row.legal_name ?? row.display_name ?? 'Applicant'} · {row.entry_level} ·{' '}
                  {row.status}
                </div>
                <Select
                  label="Decision"
                  value={choices[row.application_id]?.decision ?? 'admitted'}
                  onChange={event => update(row.application_id, { decision: event.target.value })}
                  options={[
                    { value: 'admitted', label: 'Admitted' },
                    { value: 'waitlisted', label: 'Waitlisted' },
                    { value: 'rejected', label: 'Rejected' },
                  ]}
                />
                <Textarea
                  label="Reason"
                  value={choices[row.application_id]?.reason ?? ''}
                  onChange={event => update(row.application_id, { reason: event.target.value })}
                />
                <Button onClick={() => decide(row.application_id)}>Record decision</Button>
              </Stack>
            </Card>
          ))}
        </Stack>
      </Container>
    </Section>
  );
}
