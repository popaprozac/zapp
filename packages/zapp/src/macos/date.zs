// Zapp's calendar days as NSDates, in the user's calendar and time zone, which
// an NSDatePicker uses unless told otherwise.

import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { CalendarDate } from "../host.zs";

// Noon on that day, so a day whose midnight a clock change skips still has
// one. A day past its month's end rolls into the next month.
@thread(main)
export function nsDate(in date: CalendarDate): WebKit.NSDate | null {
  const parts = WebKit.NSDateComponents.alloc().init();
  parts.year = isize(date.year);
  parts.month = isize(date.month);
  parts.day = isize(date.day);
  parts.hour = 12;
  return WebKit.NSCalendar.currentCalendar.dateFromComponents(parts);
}

@thread(main)
export function calendarDate(moment: WebKit.NSDate): CalendarDate {
  const calendar = WebKit.NSCalendar.currentCalendar;
  return CalendarDate({
    year: i32(calendar.component(WebKit.NSCalendarUnitYear, fromDate: moment)),
    month: i32(calendar.component(WebKit.NSCalendarUnitMonth, fromDate: moment)),
    day: i32(calendar.component(WebKit.NSCalendarUnitDay, fromDate: moment)),
  });
}
