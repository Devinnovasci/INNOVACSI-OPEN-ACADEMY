'use client';

import * as React from 'react';
import { getClient } from '@innovasci/auth/client';
import { Alert, Button, Card, Container, Input, Section, Select, Stack } from '@innovasci/ui';

type Fee = {
  id: string;
  level: string;
  currency: string;
  amount_minor: number;
  version: number;
};
type Retainer = {
  id: string;
  user_id: string;
  legal_name: string | null;
  display_name: string | null;
  role: string;
  monthly_minor: number;
  currency: string;
};
type Rate = { id: string; item: string; role: string; amount_minor: number; unit: string };

export default function FinanceClient({ userId }: { userId: string }) {
  const [fees, setFees] = React.useState<Fee[]>([]);
  const [retainers, setRetainers] = React.useState<Retainer[]>([]);
  const [rates, setRates] = React.useState<Rate[]>([]);
  const [error, setError] = React.useState<string | null>(null);
  const [message, setMessage] = React.useState<string | null>(null);
  const [fee, setFee] = React.useState({ level: 'beginner', currency: 'NGN', amount: '' });
  const [retainer, setRetainer] = React.useState({
    user_id: '',
    role: 'Instructor',
    monthly: '',
    currency: 'NGN',
  });
  const [rate, setRate] = React.useState({
    item: '',
    role: 'Instructor',
    amount: '',
    unit: 'per_item',
  });

  const load = React.useCallback(async () => {
    const supabase = getClient();
    const [feeResult, retainerResult, rateResult] = await Promise.all([
      supabase.from('finance_fee_lines').select('*').limit(50),
      supabase.from('finance_retainers').select('*').limit(50),
      supabase.from('finance_rate_card').select('*').limit(50),
    ]);
    const firstError = feeResult.error ?? retainerResult.error ?? rateResult.error;
    if (firstError) setError(firstError.message);
    else {
      setFees((feeResult.data ?? []) as Fee[]);
      setRetainers((retainerResult.data ?? []) as Retainer[]);
      setRates((rateResult.data ?? []) as Rate[]);
    }
  }, []);

  React.useEffect(() => {
    load();
  }, [load]);

  async function addFee(event: React.FormEvent) {
    event.preventDefault();
    setError(null);
    setMessage(null);
    const { error: feeError } = await getClient().rpc('create_fee_line', {
      p_scope_type: 'academy',
      p_scope_id: null,
      p_level: fee.level,
      p_currency: fee.currency,
      p_amount_minor: Math.round(Number(fee.amount) * 100),
      p_reason: 'Finance screen',
      p_approved_by: userId,
    });
    if (feeError) setError(feeError.message);
    else {
      setMessage('Fee line created.');
      load();
    }
  }

  async function addRetainer(event: React.FormEvent) {
    event.preventDefault();
    setError(null);
    setMessage(null);
    const { error: retainerError } = await getClient().rpc('set_retainer', {
      p_user_id: retainer.user_id,
      p_role: retainer.role,
      p_monthly_minor: Math.round(Number(retainer.monthly) * 100),
      p_currency: retainer.currency,
    });
    if (retainerError) setError(retainerError.message);
    else {
      setMessage('Retainer set.');
      load();
    }
  }

  async function addRate(event: React.FormEvent) {
    event.preventDefault();
    setError(null);
    setMessage(null);
    const { error: rateError } = await getClient().rpc('set_rate_card', {
      p_item: rate.item,
      p_role: rate.role,
      p_amount_minor: Math.round(Number(rate.amount) * 100),
      p_unit: rate.unit,
    });
    if (rateError) setError(rateError.message);
    else {
      setMessage('Rate card set.');
      load();
    }
  }

  return (
    <Section variant="default" size="lg">
      <Container size="xl">
        <Stack gap={6}>
          <h1>Finance</h1>
          {error && <Alert variant="error">{error}</Alert>}
          {message && <Alert variant="success">{message}</Alert>}

          <Card variant="elevated" padding="lg">
            <form onSubmit={addFee}>
              <Stack gap={3}>
                <h2>Programme fee</h2>
                <Select
                  label="Level"
                  value={fee.level}
                  onChange={event => setFee({ ...fee, level: event.target.value })}
                  options={[
                    { value: 'beginner', label: 'Beginner' },
                    { value: 'intermediate', label: 'Intermediate' },
                    { value: 'advanced', label: 'Advanced' },
                  ]}
                />
                <Select
                  label="Currency"
                  value={fee.currency}
                  onChange={event => setFee({ ...fee, currency: event.target.value })}
                  options={[
                    { value: 'NGN', label: 'NGN' },
                    { value: 'USD', label: 'USD' },
                  ]}
                />
                <Input
                  label="Amount"
                  type="number"
                  value={fee.amount}
                  onChange={event => setFee({ ...fee, amount: event.target.value })}
                  required
                />
                <Button type="submit">Add fee line</Button>
              </Stack>
            </form>
          </Card>

          <Card variant="elevated" padding="lg">
            <form onSubmit={addRetainer}>
              <Stack gap={3}>
                <h2>Salary / retainer</h2>
                <Input
                  label="Staff user id"
                  value={retainer.user_id}
                  onChange={event => setRetainer({ ...retainer, user_id: event.target.value })}
                  required
                />
                <Input
                  label="Monthly amount"
                  type="number"
                  value={retainer.monthly}
                  onChange={event => setRetainer({ ...retainer, monthly: event.target.value })}
                  required
                />
                <Select
                  label="Currency"
                  value={retainer.currency}
                  onChange={event => setRetainer({ ...retainer, currency: event.target.value })}
                  options={[
                    { value: 'NGN', label: 'NGN' },
                    { value: 'USD', label: 'USD' },
                  ]}
                />
                <Button type="submit">Set retainer</Button>
              </Stack>
            </form>
          </Card>

          <Card variant="elevated" padding="lg">
            <form onSubmit={addRate}>
              <Stack gap={3}>
                <h2>Rate card</h2>
                <Input
                  label="Item"
                  value={rate.item}
                  onChange={event => setRate({ ...rate, item: event.target.value })}
                  required
                />
                <Input
                  label="Amount"
                  type="number"
                  value={rate.amount}
                  onChange={event => setRate({ ...rate, amount: event.target.value })}
                  required
                />
                <Button type="submit">Set rate</Button>
              </Stack>
            </form>
          </Card>

          <Card variant="outlined" padding="lg">
            <Stack gap={2}>
              <h2>Latest fee lines</h2>
              {fees.map(item => (
                <div key={item.id}>
                  {item.level} · {item.currency} · {item.amount_minor / 100} · v{item.version}
                </div>
              ))}
            </Stack>
          </Card>
          <Card variant="outlined" padding="lg">
            <Stack gap={2}>
              <h2>Latest retainers</h2>
              {retainers.map(item => (
                <div key={item.id}>
                  {item.legal_name ?? item.display_name ?? item.user_id} · {item.role} ·{' '}
                  {item.currency} {item.monthly_minor / 100}
                </div>
              ))}
            </Stack>
          </Card>
          <Card variant="outlined" padding="lg">
            <Stack gap={2}>
              <h2>Latest rate card</h2>
              {rates.map(item => (
                <div key={item.id}>
                  {item.item} · {item.role} · {item.amount_minor / 100} {item.unit}
                </div>
              ))}
            </Stack>
          </Card>
        </Stack>
      </Container>
    </Section>
  );
}
