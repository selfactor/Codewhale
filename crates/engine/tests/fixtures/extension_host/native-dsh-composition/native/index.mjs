import { mountReviewedComposition } from '@stui/dsh-composition'
import spec from './composition.json' with { type: 'json' }
export async function apply(ctx) {
  await mountReviewedComposition(ctx, new URL('../source/', import.meta.url).href, spec)
}
