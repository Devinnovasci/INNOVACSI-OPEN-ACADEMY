# Document templates

Same engine and rules as the InnovaSci Open University pack, written for the Academy (Master Prompt v1.8, section 13, and Sub-Master Prompt G):

- Nothing about the Academy is hardcoded. Everything comes from data/institution_profile.json. An empty optional field is omitted (no blank label). The recognition statement stays empty until the lawyer approves its wording (Launch Gate L3).
- Each document type has one row in data/document_types.json (seal, signature, watermark strength, QR, orientation, print-friendly, signatories, stamp). A new document type is a new template plus a new row, no new code.
- data/required_fields.json lists what blocks issue when missing.
- Each issued document keeps a frozen snapshot of the profile version used (the engine writes *.snapshot.json).
- Logos, stamps and watermarks are read from ../2-brand. Nothing is duplicated.

## Documents

| Document                                                           | Source   | Frame                                       | Watermark | Signed by (digital)                                                  | QR  |
| ------------------------------------------------------------------ | -------- | ------------------------------------------- | --------- | -------------------------------------------------------------------- | --- |
| admission_letter                                                   | Master   | letterhead                                  | light     | Registrar, Admission Officer                                         | yes |
| transcript (paginated by level)                                    | Master   | record header, Academy seal, Official stamp | strong    | Registrar, Academic Director                                         | yes |
| certificate (landscape)                                            | Master   | border, seal, Official stamp                | strongest | Academic Director, Registrar                                         | yes |
| exam_slip                                                          | Master   | record header                               | light     | none                                                                 | yes |
| enrolment_confirmation                                             | Master   | record header                               | light     | none                                                                 | yes |
| invoice                                                            | Master   | letterhead                                  | none      | none                                                                 | no  |
| receipt                                                            | Master   | letterhead, Paid stamp                      | none      | Finance Office stamp                                                 | yes |
| virtual_id_card (85.6 x 54 mm, front and back)                     | Master   | card                                        | none      | none                                                                 | yes |
| letterhead (official letters, circulars)                           | Master   | letterhead                                  | none      | relevant officer                                                     | no  |
| scholarship_award_letter                                           | Master   | letterhead                                  | light     | Registrar, Finance Officer                                           | yes |
| statement_of_result                                                | Master   | record header, Provisional stamp            | strong    | none                                                                 | yes |
| certificate_clearance_form                                         | Master   | letterhead                                  | light     | Finance Officer, Examination Officer, Registrar                      | yes |
| proof_of_enrolment                                                 | Master   | letterhead, Official stamp                  | light     | Registrar                                                            | yes |
| status_change_letter (leave, deferment, withdrawal, family change) | Master   | letterhead                                  | light     | Registrar, Programme Lead                                            | yes |
| refund_voucher                                                     | Master   | letterhead                                  | none      | Finance Officer                                                      | yes |
| certified_true_copy                                                | Master   | letterhead, Certified True Copy stamp       | strong    | Registrar                                                            | yes |
| certificate_of_service                                             | Master   | letterhead, Official stamp                  | light     | Academic Director                                                    | yes |
| project_approval_sheet                                             | proposed | record header                               | light     | Instructor, Associate Moderator, Programme Lead, Examinations Office | yes |

"proposed" means the Master gives the workflow (marking, moderation, similarity check, AI-use declaration, portfolio) but no document for it. Confirm it, or remove its row.

## Differences from the University pack

The University's course registration form became the level enrolment confirmation (the curriculum is fixed). Graduation clearance became the certificate clearance form (five checks, CF17). Enrolment verification became proof of enrolment. The transcript is paginated by level, with tests 20%, project 40% and exam 40% and the Distinction, Merit and Pass bands, and no GPA. The project approval sheet has no external examiner (the Academy has no external reviewer at launch). Two documents are new: certified true copy and certificate of service.

## Use

    python3 engine.py <document_type> <data.json> <out.html> [profile.json]
    python3 build_samples.py              all 18 sample PDFs into samples/
    python3 build_brand_sheets.py         brand sheet and blank letterheads

Needs Python 3, Playwright with Chromium, reportlab (QR codes) and the fonts Inter and Lora.

## Samples

Every sample uses fictional SAMPLE data. The base samples use the real profile, so address, RC number, TIN and bank lines are absent, as they will be until filled. invoice-with-sample-RC-and-address.pdf and admission_letter-with-sample-profile.pdf show a filled profile.
The QR codes in samples point to verify.example.org and are placeholders. The real verification address is supplied by the platform at issue; until the Academy zone is delegated, it is a `*.vercel.app` host.
