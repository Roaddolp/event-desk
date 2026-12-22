Status definitions

- Not gathered: 40 minus existing events; not a list of missing event records.
- Not submitted: private drafts; assignment-level missing target slots are also
  included when displaying 40 minus submitted. Supervisor sees aggregate counts.
- Required details present: title, description, venue, dates and categories exist.
  This is not factual verification or approval, and does not measure private
  correction progress. Submission performs additional server validation.
- Awaiting review: submitted with pending review (including resubmissions).
- Changes requested: submitted version returned by supervisor. Private correction
  does not change this status; resubmission returns it to awaiting review.
- Approved: submitted and approved. Forty approved events means Review complete,
  independently of Facebook documentation and payment.
- Missing Facebook link: approved event with no recorded publication.
- Facebook link recorded: at least one recorded publication; count distinct events,
  not number of links. This does not independently verify Facebook publication.

Event status and city filters combine. Changing batch resets both filters. Status
filters never broaden database permissions; supervisors cannot browse private
drafts. Dashboard task actions open the matching event status filter. Missing
slots and private-draft counts are not linked to supervisor event details.

Workspace reads use pagination for batches, events and publications so the initial
API result limit does not silently truncate counts or publication filters.
