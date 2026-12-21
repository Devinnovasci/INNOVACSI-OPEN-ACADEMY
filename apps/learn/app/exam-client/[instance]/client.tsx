'use client';

import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Card, Notice } from '@innovasci/ui';
import { reportEvent, saveAnswers, submitInstance } from '../actions';

export interface Paper {
  instance_id: string;
  status: string;
  window_end: string | null;
  duration_min: number | null;
  sitting_type: string;
  answers: Record<string, string>;
  questions: { id: string; stem: string; options: string[] | Record<string, string> | null }[];
}

function optionEntries(options: Paper['questions'][number]['options']) {
  if (!options) return [];
  if (Array.isArray(options)) {
    return options.map((label, index) => ({ key: String.fromCharCode(65 + index), label }));
  }
  return Object.entries(options).map(([key, label]) => ({ key, label: String(label) }));
}

export function ExamClient({ paper }: { paper: Paper }) {
  const [step, setStep] = useState<'check' | 'rules' | 'sitting' | 'submitted'>(
    paper.status === 'submitted' ? 'submitted' : 'check',
  );
  const [read, setRead] = useState(false);
  const [answers, setAnswers] = useState<Record<string, string>>(paper.answers ?? {});
  const [flags, setFlags] = useState<Record<string, boolean>>({});
  const [saving, setSaving] = useState<'idle' | 'saving' | 'saved' | 'error'>('idle');
  const [error, setError] = useState<string | null>(null);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  // The timer comes from the server window and duration, never from the browser's own clock alone.
  const deadline = useMemo(() => {
    const duration = (paper.duration_min ?? 60) * 60_000;
    const fromNow = Date.now() + duration;
    return paper.window_end ? Math.min(new Date(paper.window_end).getTime(), fromNow) : fromNow;
  }, [paper.window_end, paper.duration_min]);
  const [remaining, setRemaining] = useState(() => Math.max(0, deadline - Date.now()));

  useEffect(() => {
    const tick = setInterval(() => setRemaining(Math.max(0, deadline - Date.now())), 1000);
    return () => clearInterval(tick);
  }, [deadline]);

  useEffect(() => {
    if (step !== 'sitting') return;
    const onVisibility = () => {
      if (document.visibilityState === 'hidden') void reportEvent(paper.instance_id, 'focus_loss');
    };
    document.addEventListener('visibilitychange', onVisibility);
    return () => document.removeEventListener('visibilitychange', onVisibility);
  }, [paper.instance_id, step]);

  const queueSave = useCallback(
    (next: Record<string, string>) => {
      setSaving('saving');
      if (timer.current) clearTimeout(timer.current);
      timer.current = setTimeout(async () => {
        const failure = await saveAnswers(paper.instance_id, next);
        setSaving(failure ? 'error' : 'saved');
        if (failure) setError(failure);
      }, 800);
    },
    [paper.instance_id],
  );

  function choose(questionId: string, key: string) {
    const next = { ...answers, [questionId]: key };
    setAnswers(next);
    queueSave(next);
  }

  const clock = `${Math.floor(remaining / 60000)}:${String(Math.floor((remaining % 60000) / 1000)).padStart(2, '0')}`;

  if (step === 'submitted') {
    return (
      <Card title="Submitted">
        <Notice kind="ok">Your answers are in. You can close this window.</Notice>
        <p>If the platform failed during the sitting, the re-sit or extension process applies automatically.</p>
      </Card>
    );
  }

  if (step === 'check') {
    return (
      <Card title="System check">
        <ul>
          <li>Connection: this page loaded, so the connection works.</li>
          <li>Timer: {paper.duration_min ?? 60} minutes, or the exam window if that ends sooner.</li>
          <li>Sitting type: {paper.sitting_type.replace(/_/g, ' ')}.</li>
        </ul>
        <button type="button" onClick={() => setStep('rules')}>
          Continue
        </button>
      </Card>
    );
  }

  if (step === 'rules') {
    return (
      <Card title="The rules, in plain language">
        <ul>
          <li>Your answers save as you go. A dropped connection resumes where you stopped.</li>
          <li>Leaving this tab is recorded and shown to the Examination Officer.</li>
          <li>No answers and no other student&apos;s data reach this screen.</li>
          <li>If the platform fails for more than fifteen minutes, you get a re-sit or an equal extension.</li>
        </ul>
        <label className="check">
          <input type="checkbox" checked={read} onChange={(event) => setRead(event.currentTarget.checked)} /> I have read
          the rules
        </label>
        <p>
          <button type="button" onClick={() => setStep('sitting')} disabled={!read}>
            Start
          </button>
        </p>
      </Card>
    );
  }

  return (
    <>
      <div className="row" aria-live="polite">
        <strong>Time left: {clock}</strong>
        <span className="small">
          {saving === 'saving' ? 'Saving…' : saving === 'saved' ? 'Saved' : saving === 'error' ? 'Not saved' : ''}
        </span>
      </div>
      {error ? <Notice kind="error">{error}</Notice> : null}

      {paper.questions.map((question, index) => (
        <Card key={question.id} title={`Question ${index + 1}`}>
          <p>{question.stem}</p>
          <fieldset>
            <legend className="small">Choose one answer</legend>
            {optionEntries(question.options).map((option) => (
              <label key={option.key} className="check">
                <input
                  type="radio"
                  name={question.id}
                  value={option.key}
                  checked={answers[question.id] === option.key}
                  onChange={() => choose(question.id, option.key)}
                />
                {option.key}. {option.label}
              </label>
            ))}
          </fieldset>
          <button
            type="button"
            className="quiet"
            aria-pressed={Boolean(flags[question.id])}
            onClick={() => setFlags((value) => ({ ...value, [question.id]: !value[question.id] }))}
          >
            {flags[question.id] ? 'Unflag' : 'Flag for review'}
          </button>
        </Card>
      ))}

      <Card title="Submit">
        <p>
          You answered {Object.keys(answers).length} of {paper.questions.length} questions. Submitting is final for this
          instance.
        </p>
        <button
          type="button"
          onClick={async () => {
            const failure = await submitInstance(paper.instance_id);
            if (failure) setError(failure);
            else setStep('submitted');
          }}
        >
          Submit my answers
        </button>
      </Card>
    </>
  );
}
