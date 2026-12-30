# The embedded profile

For chips with memory to spare: exceptions that propagate, controlled types, a heap, `Ada.Containers`, `Ada.Strings.Unbounded`, and tasking as in `light_tasking`. A small program takes about 30 KB of flash and 9 KB of RAM besides the stacks.

## Exceptions

`raise` costs nothing where it does not happen, and much where it does: it reads tables, frame by frame. Take it for errors, not for control flow.

| Stack that one `raise` needs | Handler | Handler with `when E :` |
|---|---|---|
| Cortex-M | 1.5 KB | 2.0 KB |
| RISC-V, 32 bits | 4.4 KB | 4.8 KB |
| RISC-V, 64 bits | 6.1 KB | 6.8 KB |

This comes on top of what the program uses at that point. A run-time check that fails is a `raise` as well. The defaults for `Main_Stack_Size` and `Default_Task_Stack_Size` leave room for it.

An occurrence takes about 0.5 KB from the heap (more on 64-bit processors) until its handler ends. If the heap is empty, it comes from a reserve of `Exception_Reserve` places, by default 2. So `Storage_Error` can always be handled. If the reserve is used up too, the program stops with *no memory for an exception*.

**No handler, in the main program or in a task:** the last chance handler writes to the console and stops the whole program, or restarts the chip with `Restart_On_Fault = true`. Objects of the task are finalized before.

```
unhandled exception: UNHANDLED_TASK.LOST
message: from the task
traceback: 0x80004c5 0x8000529 0x8001537
```

Tracebacks need the binder switch `-E` (`package Binder is for Default_Switches ("Ada") use ("-E");`). They are return addresses, so ask for the address before:

```bash
llvm-addr2line -fe program.elf 0x80004c3 0x8000527 0x8001535
```

To let a task survive its errors, put a handler with `when others` around the body of its loop.

An exception must not leave an interrupt handler or a subprogram that C or assembler has called: there is no frame above that could take it.

## Heap

The heap is all memory behind the variables, up to the end of the RAM. `Heap_Reserve` makes the link fail if less than that is left. It is one list of blocks, first fit, and a block that is freed joins its free neighbours. Time grows with the number of blocks. Tasks may share it, interrupt handlers must not use it: `new` and `Unchecked_Deallocation` mask interrupts while they look for a block.

`new` raises `Storage_Error`, freeing a block twice `Program_Error`.

## Limits

- **GNAT-LLVM 16.1.7 does not find a handler around `new`** in the same subprogram, or in one that is inlined into it: the exception goes to the last chance handler, because the compiler believes that `new` never raises. Until that is corrected, use the pool explicitly where `Storage_Error` has to be handled. The heap is the same:

  ```ada
  with System.Pool_Global;
  ...
  pragma Default_Storage_Pool (System.Pool_Global.Global_Pool_Object);
  ```

- Containers of a class-wide type (`Indefinite_Vectors` of `Shape'Class`) do not compile, since `System.Strings.Stream_Ops` is not there. GNAT's own embedded runtimes have this limit too. Containers of access values do.
- One processor core.
- Tasking is that of the Jorvik profile: no `abort`, no `select`, no tasks that are created at run time.
