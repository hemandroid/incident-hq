#include "cart.h"

namespace nimbus {

// Defined out of line so the compiler cannot see that session_ is always null.
Cart::Cart() : session_(nullptr) {}

int Cart::checkout() const { return session_->items; }

}  // namespace nimbus
