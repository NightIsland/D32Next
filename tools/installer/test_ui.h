/* test_ui.h - the spacing rule of every drawn view (docs/investigations/installer-c.md, rule 10), checked on the host screen
   array after ui_draw (include after ui_zxn.c): a blank row after the title, a blank row between the body and the menu, a
   blank row above the footer.  Returns 0 if the view keeps them, else what is missing. */
static int row_blank(int row)
{
    int s, c;
    for (s = 0; s < 8; s++) for (c = 0; c < 32; c++) if (host_scr[((row & 0x18) << 8) + ((row & 7) << 5) + s * 256 + c]) return 0;
    return 1;
}

static const char *gapcheck(const struct view *v)
{
    int b, first = v->nitem ? itemrow[0] - (v->item[0].pre[0] && v->item[0].pre[0] != '\n') : 0;

    if (row_blank(0)) return "no title";
    for (b = 1; b < 23 && !row_blank(b); b++);
    if (b >= 22) return "no blank row after the title";
    if (!row_blank(22)) return "no blank row above the footer";
    if (v->nitem && !row_blank(first - 1)) return "no blank row before the menu";
    if (v->nitem && v->body[0] && b >= first - 1) return "no blank row between the title and the body, or the body and the menu";
    return 0;
}
