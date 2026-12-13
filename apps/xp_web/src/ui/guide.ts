/** Where the guide is read, as the Mac app links it. */
const guideBase = 'https://github.com/AbdurahmanAlmehdi/x-path/blob/main/docs/guide/'

/** The guide page [page] (`runners.md`), at [anchor] when given. */
export function guideUrl(page: string, anchor?: string): string {
  return `${guideBase}${page}${anchor ? `#${anchor}` : ''}`
}
