#ifndef CPP_NIMBUS_CART_H_
#define CPP_NIMBUS_CART_H_

namespace nimbus {

struct Session {
  int items = 0;
};

class Cart {
 public:
  Cart();
  // Reads through the session pointer, which is never set: EXC_BAD_ACCESS.
  int checkout() const;

 private:
  Session* session_;
};

struct Inventory {
  // Logs and aborts: SIGABRT.
  [[noreturn]] static void sync();
};

}  // namespace nimbus

#endif
