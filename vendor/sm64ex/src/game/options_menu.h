#ifndef OPTIONS_MENU_H
#define OPTIONS_MENU_H

void optmenu_toggle(void);
void optmenu_draw(void);
void optmenu_draw_prompt(void);
void optmenu_check_buttons(void);

extern u8 optmenu_open;

#ifdef TARGET_EVERCADE
u8 optmenu_is_binding(void);
#endif

#endif // OPTIONS_MENU_H
