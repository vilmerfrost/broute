# broute

**Multi-provider win-rate model router & live spin-loop detector, written in Blood.**

`broute` mines real local session transcripts to measure which models actually win each task class, routes new tasks in `<2 ms` strictly among qualified models with clean quota headroom, and catches spinning agents wasting tokens in real time.

See [DESIGN.md](DESIGN.md), [PLAN.md](PLAN.md), and [STATUS.md](STATUS.md).
