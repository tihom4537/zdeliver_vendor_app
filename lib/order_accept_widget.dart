import 'package:flutter/material.dart';

class OrderAcceptWidget extends StatefulWidget {
  final Map<String, dynamic> orderDetails;
  final VoidCallback? onViewMap;
  final VoidCallback? onStartDelivery;

  const OrderAcceptWidget({
    super.key,
    required this.orderDetails,
    this.onViewMap,
    this.onStartDelivery,
  });

  @override
  State<OrderAcceptWidget> createState() => _OrderAcceptWidgetState();
}

class _OrderAcceptWidgetState extends State<OrderAcceptWidget>
    with TickerProviderStateMixin {
  late AnimationController _cardAnimationController;
  late Animation<Offset> _cardOffsetAnimation;

  late AnimationController _pulseAnimationController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();

    // Card slide-up animation
    _cardAnimationController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );

    _cardOffsetAnimation = Tween<Offset>(
      begin: const Offset(0, 1), // Start from bottom
      end: Offset.zero, // End at original position
    ).animate(
      CurvedAnimation(
        parent: _cardAnimationController,
        curve: Curves.easeOutQuart,
      ),
    );

    // Pulse animation for the notification
    _pulseAnimationController = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    );

    _pulseAnimation = Tween<double>(
      begin: 0.8,
      end: 1.0,
    ).animate(
      CurvedAnimation(
        parent: _pulseAnimationController,
        curve: Curves.easeInOut,
      ),
    );

    // Start card animation as soon as widget is built
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _cardAnimationController.forward().then((_) {
        // Start pulse animation after card animation completes
        _pulseAnimationController.repeat(reverse: true);
      });
    });

    print(
      'OrderAssignmentWidget initialized with order details: ${widget.orderDetails}',
    );
  }

  @override
  void dispose() {
    _cardAnimationController.dispose();
    _pulseAnimationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Ensure the widget is still mounted before accessing widget properties
    if (!mounted) return const SizedBox.shrink();

    return SlideTransition(
      position: _cardOffsetAnimation,
      child: Card(
        color: Colors.white,
        margin: EdgeInsets.fromLTRB(8, 0, 8, 80),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(16),
            topRight: Radius.circular(16),
          ),
        ),
        elevation: 8,
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Order Assignment Header
              AnimatedBuilder(
                animation: _pulseAnimation,
                builder: (context, child) {
                  return Transform.scale(
                    scale: _pulseAnimation.value,
                    child: Container(
                      width: double.infinity,
                      padding: EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                      decoration: BoxDecoration(
                        color: Color(0xFF49C71F).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Color(0xFF49C71F),
                          width: 1.5,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.assignment_outlined,
                            color: Color(0xFF49C71F),
                            size: 24,
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Order Assigned!',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF49C71F),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),

              SizedBox(height: 16),

              // Assignment Message
              Container(
                width: double.infinity,
                padding: EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.blue.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'You have been assigned an order!',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.blue.shade800,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Please deliver it to the location displayed on the map.',
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.blue.shade700,
                      ),
                    ),
                  ],
                ),
              ),

              SizedBox(height: 16),

              // Order Details
              // Row(
              //   crossAxisAlignment: CrossAxisAlignment.start,
              //   children: [
              //     Icon(
              //       Icons.location_on_outlined,
              //       color: Colors.red,
              //       size: 20,
              //     ),
              //     SizedBox(width: 8),
                  // Text(
                  //   'Location: ',
                  //   style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  // ),
                  // SizedBox(width: 8),
                  // Expanded(
                  //   child: Text(
                  //     widget.orderDetails['data']['address'] ??
                  //         'Unknown location',
                  //     style: TextStyle(
                  //       fontSize: 16,
                  //       fontWeight: FontWeight.w500,
                  //     ),
                  //   ),
                  // ),
              //   ],
              // ),

              SizedBox(height: 12),

              // Row(
              //   children: [
              //     Icon(
              //       Icons.shopping_cart_outlined,
              //       color: Colors.orange,
              //       size: 20,
              //     ),
              //     SizedBox(width: 8),
                  // Text(
                  //   'Order type: ',
                  //   style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  // ),
                  // SizedBox(width: 8),
                  // Text(
                  //   widget.orderDetails['data']['cart_type'] ??
                  //       'Unknown cart type',
                  //   style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                  // ),
              //   ],
              // ),

              SizedBox(height: 20),

              // // Action Buttons
              // Row(
              //   children: [
              //     Expanded(
              //       child: ElevatedButton.icon(
              //         onPressed: widget.onViewMap,
              //         icon: Icon(Icons.map_outlined),
              //         label: Text('View on Map'),
              //         style: ElevatedButton.styleFrom(
              //           backgroundColor: Colors.blue,
              //           foregroundColor: Colors.white,
              //           elevation: 2,
              //           minimumSize: const Size(0, 45),
              //           shape: RoundedRectangleBorder(
              //             borderRadius: BorderRadius.circular(8),
              //           ),
              //         ),
              //       ),
              //     ),
              //     SizedBox(width: 12),
              //     Expanded(
              //       child: ElevatedButton.icon(
              //         onPressed: widget.onStartDelivery,
              //         icon: Icon(Icons.delivery_dining),
              //         label: Text('Start Delivery'),
              //         style: ElevatedButton.styleFrom(
              //           backgroundColor: Color(0xFF49C71F),
              //           foregroundColor: Colors.white,
              //           elevation: 2,
              //           minimumSize: const Size(0, 45),
              //           shape: RoundedRectangleBorder(
              //             borderRadius: BorderRadius.circular(8),
              //           ),
              //         ),
              //       ),
              //     ),
              //   ],
              // ),
            ],
          ),
        ),
      ),
    );
  }
}