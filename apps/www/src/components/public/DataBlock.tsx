import { isApprovedDataKey } from '@/lib/publicContent.mjs';
import {
  getCatalogue,
  getContact,
  getEntryRequirements,
  getFees,
  getIntakeStatus,
  getIntakes,
  getLegalDocuments,
  getScholarships,
  getTimetable,
  getWebinars,
} from '@/lib/content';
import {
  ContactDetails,
  EntryRequirements,
  FeeSchedule,
  IntakeSchedule,
  LegalDocument,
  ProgrammeCatalogue,
  ScholarshipCatalogue,
  Timetable,
  VerificationCallout,
} from './PublicSections';

export async function DataBlock({ dataKey, slug }: { dataKey: string; slug: string }) {
  if (!isApprovedDataKey(dataKey)) return null;

  switch (dataKey) {
    case 'catalogue':
      return <ProgrammeCatalogue rows={await getCatalogue()} />;
    case 'fees':
      return <FeeSchedule rows={await getFees()} />;
    case 'dates': {
      const [windows, intakes, webinars] = await Promise.all([
        getIntakes(),
        getIntakeStatus(),
        getWebinars(),
      ]);
      return <IntakeSchedule windows={windows} rows={intakes} webinars={webinars} />;
    }
    case 'timetable':
      return <Timetable rows={await getTimetable()} />;
    case 'scholarships':
      return <ScholarshipCatalogue rows={await getScholarships()} />;
    case 'entry_requirements':
      return <EntryRequirements rows={await getEntryRequirements()} />;
    case 'legal':
      return <LegalDocument code={slug} rows={await getLegalDocuments()} />;
    case 'contact':
      return <ContactDetails rows={await getContact()} />;
    case 'verification':
      return <VerificationCallout />;
    default:
      return null;
  }
}
