with System;

package Unhandled_Task is

   Lost : exception;

   task Loser with Priority => System.Default_Priority + 1;

end Unhandled_Task;
