"""Count public list callbacks, including those interrupted before the draw returned."""
import argparse
import json

import filtered_transfer_history
import list_cap_history
import list_transfer_history
import list_total
import list_late_health
import list_copy_budget
import list_order
import list_total_budget
import pair_filter_history
import pair_health_history
import singleton_history
import singleton_stalled
import signed_pair_history
import signed_pair_relax
import signed_pair_passes
import signed_pair_precision
from stacked_replay import compare_rows


def run(law, seed, subset=None):
    if law == "total-budget":
        return list_total_budget.public(seed,subset)
    if law == "order":
        return list_order.public(seed,subset)
    if law == "copy-budget":
        return list_copy_budget.public(seed,subset)
    if law == "late-health":
        return list_late_health.public(seed,subset)
    if law == "total":
        return list_total.public(seed,subset)
    module = {'cap': list_cap_history, 'transfer': list_transfer_history,
              'filtered': filtered_transfer_history, 'pair': pair_filter_history,
              'health': pair_health_history, 'singleton': singleton_history,
              'stalled': singleton_stalled, 'signed': signed_pair_history, 'relax': signed_pair_relax, 'passes': signed_pair_passes, 'precision': signed_pair_precision}[law]
    _, histories, _ = module.campaign(seed)
    rows, predictions = [], {}
    for history in histories:
        for step, request, result in history:
            if subset not in (None, step):
                continue
            key = json.dumps(request, sort_keys=True)
            calls = [e['draws'] for e in result['trace']]
            outcome = dict(calls=calls, status=calls[-1])
            if step == 'strict':
                outcome = dict(calls=calls, status='filter_too_much')
            if step == 'empty':
                outcome = dict(calls=calls, status='unsatisfiable')
            if step in ('short', 'partial', 'blocked'):
                outcome = dict(calls=calls, status='returned')
            if step.endswith('repair') or step in ('refilter', 'rounded'):
                outcome = dict(calls=calls*4, status='miss')
            if request.get("observe_rejection"):
                outcome["reached_assertion"] = [step != "refilter"] * len(outcome["calls"])
            if key in predictions:
                if predictions[key] != outcome:
                    raise ValueError('inconsistent repeated request')
                continue
            predictions[key] = outcome
            rows.append((step, request))
    if not rows:
        raise ValueError('empty subset')
    return compare_rows('list-'+law+'-public', seed, rows,
                        lambda p: predictions[json.dumps(p, sort_keys=True)])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('law', choices=["late-health","copy-budget","order",'total','total-budget','cap', 'transfer', 'filtered', 'pair', 'health', 'singleton', 'stalled', 'signed', 'relax', 'passes', 'precision'])
    parser.add_argument('--seed', required=True, type=int)
    parser.add_argument('--subset')
    args = parser.parse_args()
    print(json.dumps(run(args.law, args.seed, args.subset), indent=2))
